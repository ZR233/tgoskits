# TGOS Studio 硬件工具

Studio、远程工作区、测试发现、实验配置、板卡 server 和 Agent 运行流程统一使用 `hardware-adaptation` 技能。本文只保留开发者需要查阅的命令、目录和实现契约，避免与技能维护两套操作步骤。

## 命令入口

在 TGOSKits 根目录运行。所有命令都以当前 checkout 的 `--help` 和实际输出为准。

```sh
# Studio 实例
cargo xtask studio
cargo xtask studio status
cargo xtask studio list
cargo xtask studio restart
cargo xtask studio stop

# 实验配置
cargo xtask experiment templates --os arceos
cargo xtask experiment create NAME --os arceos --preset qemu-aarch64
cargo xtask experiment clone NAME NEW_NAME
cargo xtask experiment list
cargo xtask experiment show NAME
cargo xtask experiment run NAME

# 工作台事实、计划和运行
cargo xtask hardware doctor --json
cargo xtask hardware inspect --preset PRESET --json
cargo xtask hardware plan list --json
cargo xtask hardware context 'TGOS_REFERENCE' --json
cargo xtask hardware export --format zip --output studio.zip
```

### 直接打开远程 Studio

Linux 或 macOS 的浏览器主机可以直接复制下面的一条命令。它会探测远端能力、启动 Studio、建立回环 SSH 转发并输出可点击链接，不需要本地仓库文件。

```sh
h=10.3.10.9;u=zhourui;c=/home/zhourui/.codex/worktrees/7cb8/tgoskits-dev;p=50996;t=$u@$h;j=$(ssh -T -o BatchMode=yes "$t" "export PATH=\$HOME/.cargo/bin:\$PATH; command -v cargo >/dev/null || { echo cargo_missing >&2; exit 41; }; test -d '$c' || { echo checkout_missing >&2; exit 42; }; cd '$c' && cargo xtask studio --json") || { echo "Studio 主机探测失败，请检查 SSH 用户、主机和 checkout 路径" >&2; exit 1; }; r=$(printf '%s' "$j" | python3 -c 'import json,sys; print(json.load(sys.stdin)["port"])'); k=$(printf '%s' "$j" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ticket"])'); ssh -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -fNT -L 127.0.0.1:$p:127.0.0.1:$r "$t" || { echo "SSH 转发失败" >&2; exit 1; }; echo "http://localhost:$p/#pair=$k"
```

Windows 浏览器主机也不需要下载仓库文件。直接复制下面的一条 PowerShell 命令即可完成探测、启动、转发和打开浏览器。目标主机必须是真正运行 Studio 的 Linux 主机，板卡 server 不能代替 Studio 主机。

```powershell
$h='10.3.10.9';$u='zhourui';$c='/home/zhourui/.codex/worktrees/7cb8/tgoskits-dev';$p=50996;$t="$u@$h";try{$j=ssh -T -o BatchMode=yes $t "export PATH=\`$HOME/.cargo/bin:\`$PATH;command -v cargo>/dev/null||{echo cargo_missing>&2;exit 41;};test -d '$c'||{echo checkout_missing>&2;exit 42;};cd '$c'&&cargo xtask studio --json"|ConvertFrom-Json;if(!$j.port -or !$j.ticket){throw '远端 Studio 返回无效'};$s=Start-Process ssh -ArgumentList @('-N','-o','ExitOnForwardFailure=yes','-o','ServerAliveInterval=30','-L',"127.0.0.1:$p`:127.0.0.1:$($j.port)",$t)-PassThru;Start-Sleep -Milliseconds 800;if($s.HasExited){throw 'SSH 转发失败'};Start-Process "http://localhost:$p/#pair=$($j.ticket)";Write-Host "Studio 已打开，关闭此窗口结束转发";Wait-Process $s.Id}catch{Write-Error "Studio 连接失败。请确认主机、用户名、checkout 路径和 cargo xtask studio。$($_.Exception.Message)"}
```

配对令牌只允许使用一次，短时间内有效。页面完成配对后会从地址栏移除令牌。关闭 PowerShell 或按脚本输出的命令停止转发即可结束本次会话。

仓库中的 `studio-ssh.ps1` 适合已经检出 TGOSKits 的 Windows 用户。远程用户优先使用上面的单行命令。

实体板运行可以在单次实验命令中传入 `--server SERVER` 和可选的 `--board-type BOARD_TYPE`。查询板型使用 `cargo xtask experiment boards --server SERVER`。不传 server 时才沿用项目已有配置。不要把凭据放入命令行。

## 工作区与运行数据

每个 checkout 或 worktree 有独立的 Studio 实例和工作区 UUID。实例登记、配对状态和 SQLite 数据位于 `.tgos/studio/`。实验配置位于 `.tgos/experiments/NAME/`，运行记录位于 `.tgos/runs/<id>/`。实验目录只保存该实验的独立配置，不应覆盖项目原始 TOML 或其他实验目录。

运行记录中的 `run.json` 保存实际命令、来源、时间、目标和退出状态。页面引用使用 `tgos://workspace/<workspace-uuid>/run/<run-id>` 或计划节点引用，必须先通过 `cargo xtask hardware context` 在当前工作区核对。

## 计划与证据契约

计划 schema 位于 `spec/plan.schema.json`。计划版本、节点状态和事件由本地 SQLite 事务保存。并行关系使用节点 `needs` 表示，阶段只用于分组，执行顺序由依赖决定。节点状态通过 `cargo xtask hardware node update` 更新，受管运行通过 `node attach --run` 关联，普通前台输出通过 `node attach --file` 归档。

导出由 `cargo xtask hardware export` 生成 Markdown、JSON 或 ZIP。ZIP 包含历史计划、报告、事件和已关联的证据文件。导出数据可能包含设备日志和本地路径，分享前需要检查敏感信息。

## 实现边界

- `src/instance.rs` 管理工作区实例、端口、配对和生命周期。
- `src/server.rs` 提供配对后的计划查询和事件流。
- `src/experiment.rs` 将实验模板、配置和按运行 server 选择连接到 xtask 与 ostool。
- `src/store.rs` 保存计划、节点状态、事件和工作区引用。
- `src/report.rs` 导出计划历史、事件、运行关联和证据。
- `studio-ssh` 只在浏览器主机建立回环 SSH 转发，不改变远端工作区和服务的公开监听。

修改前端后在 `web` 目录执行 `npm run build`，再从根目录执行 `cargo xtask studio restart`。Rust、QEMU、板卡和恢复验证按 `hardware-adaptation` 技能及其他适用技能执行。
