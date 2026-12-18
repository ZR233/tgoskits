param(
  [Parameter(Mandatory=$true)][string]$HostName,
  [Parameter(Mandatory=$true)][string]$UserName,
  [Parameter(Mandatory=$true)][string]$Checkout,
  [int]$LocalPort = 8840
)

$ErrorActionPreference = 'Stop'
$target = "$UserName@$HostName"
$remoteJson = ssh -T -o BatchMode=yes $target "export PATH=\`$HOME/.cargo/bin:\`$PATH; cd '$Checkout' && cargo xtask studio --browser 127.0.0.1:$LocalPort --json"
if ($LASTEXITCODE -ne 0) { throw "无法在 $target 启动 Studio。请确认远端已安装 cargo xtask studio，并检查 checkout 路径。" }
$remote = $remoteJson | ConvertFrom-Json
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
