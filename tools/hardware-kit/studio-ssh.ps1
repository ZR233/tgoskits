param(
  [Parameter(Mandatory=$true)][string]$HostName,
  [Parameter(Mandatory=$true)][string]$UserName,
  [Parameter(Mandatory=$true)][string]$Checkout,
  [int]$LocalPort = 8840
)

$ErrorActionPreference = 'Stop'
$target = "$UserName@$HostName"
$probe = "export PATH=\`$HOME/.cargo/bin:\`$PATH; command -v cargo >/dev/null || { echo 'TGOS_STUDIO_ERROR=cargo_missing' >&2; exit 41; }; test -d '$Checkout' || { echo 'TGOS_STUDIO_ERROR=checkout_missing' >&2; exit 42; }; cargo xtask studio --help >/dev/null || { echo 'TGOS_STUDIO_ERROR=studio_command_missing' >&2; exit 43; }; cd '$Checkout' && cargo xtask studio --browser 127.0.0.1:$LocalPort --json"
$remoteJson = ssh -T -o BatchMode=yes $target $probe
if ($LASTEXITCODE -ne 0) {
  throw "无法在 $target 启动 Studio。请确认目标主机就是工作区所在 Linux 主机，checkout=$Checkout，并且已安装 cargo xtask studio。不要使用只提供板卡 server 的主机。"
}
$remote = $remoteJson | ConvertFrom-Json
if (!$remote.port -or !$remote.ticket) { throw "远端 Studio 返回内容无效。请检查 $target 上的 cargo xtask studio 输出。" }
$tunnel = Start-Process ssh -ArgumentList @('-N','-o','ExitOnForwardFailure=yes','-o','ServerAliveInterval=30','-L',"127.0.0.1:$LocalPort`:127.0.0.1:$($remote.port)",$target) -PassThru
try {
  Start-Sleep -Milliseconds 800
  if ($tunnel.HasExited) { throw "SSH 转发启动失败，退出码 $($tunnel.ExitCode)。" }
  $url = "http://localhost:$LocalPort/#pair=$($remote.ticket)"
  Write-Output "打开 TGOS Studio: $url"
  Write-Output "关闭转发: Stop-Process -Id $($tunnel.Id)"
  Start-Process $url
  Wait-Process -Id $tunnel.Id
} finally {
  if (!$tunnel.HasExited) { Stop-Process -Id $tunnel.Id }
}
