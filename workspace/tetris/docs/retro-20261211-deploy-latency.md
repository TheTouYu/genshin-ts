# 部署耗时复盘与快速入口

> 状态 current，2026-12-11，适用 workspace/tetris 常规 Lua 反馈迭代。

## 生效路径

| 问题 | 已落地入口 | 触发条件 | 证据 |
| --- | --- | --- | --- |
| 逐份启动 CLI 更新全部模块 | qxqy/deploy.mjs 比较内联与外部源码 | Lua、文案、布局变更 | 隔离真实地图过期 config 更新成功 |
| LocalLow 参数层级冲突 | qxqy/deploy-paths.mjs 统一根目录 | 常规与完整部署 | 路径回归 2/2 |
| 网页 API 探索耗时 | qxqy/deploy-quick.mjs | 已启动 4173 网页 | 55 份载入源码一致 |
| 构建后重复 build | deploy-quick 只调用一次 deploy | 常规更新 | 构建、写入、回读合计 7.92 秒 |

## 下一次直接执行

工作目录为本工程，先完成改动的针对性测试，然后运行。

~~~bash
node qxqy/deploy-quick.mjs
~~~

自动使用已安装模拟器根与现有 http://127.0.0.1:4173。其他环境通过 QXQY_SIMULATOR、GSTS_LOCALLOW_DIR 或 --web-url 指定。GSTS_LOCALLOW_DIR 接受 LocalLow 根和旧的 miHoYo/原神 目录。--no-web 仅用于隔离地图测量或用户指定只部署设备。

服务端图/信号有改动时使用 qxqy/deploy-mp-t14.mjs --yes，并做真实 GIL 图回读。常规 Lua 改动的部署目标为一分钟，图编译和真机双客户端行为验收独立记录耗时。

## 本轮耗时与证据

上轮采样覆盖 17:26 的构建/预检到 17:40 后的网页重载，历时至少 13 分钟。缺完整机器计时，无法精确分摊各调用。会话证据包含错误 LocalLow 重复路径、重复构建、逐份 CLI 更新以及多次网页/进程探测。

本轮使用真实地图隔离副本，人为修改已登记 tetris_config 的内联及外部源码为过期内容，再通过真实部署入口修复。完整 CLI 更新、备份、55 份源码、5 处挂载、Save/Temp 完整 SHA 和现有网页重新载入核对合计 7.918 秒，内部计时 7.82 秒。前两次测量分别为差量写入 7.56 秒、无变更加网页核对 7.04 秒。原网页 running=false，自动重启已有运行时分支待后续使用验证。

本机可复跑脚本在系统临时目录 tetris-deploy-benchmark.mjs，原始结果在 .scratch/deploy-benchmark.json。此测量写隔离地图与网页存档，真实 Save/Temp 保持上一轮部署状态。针对性测试 node --test qxqy/deploy-paths.test.mjs 为 2/2，L0 55/55，4.0 秒。

完整部署路径修正经过 --check，改动后完整双图再次写入尚未执行。

## 安全与故障

差量仍调用既有 assets:scripts update/register，保留每步源码 SHA 检查、GIL 备份和 Temp 同步。当前源码先在 GIL 与外部两处比对，缺外部副本会重写。完成后全部目标源码独立回读，Save/Temp 不一致直接失败。设备模式的外部脚本写入统一交给备份后的 CLI 更新。

网页 /api/open 携带 expectedWorkspace，保持原先的运行/停止状态，运行时通过 stop/start 取得新脚本，接口每次 5 秒超时。失败检查 device-package/deploy-quick.log 和命令退出码，先确认已完成副作用再恢复。

部署完成先报告可试玩状态。真机日志以部署后落盘的 f22/f23 为依据，f22 读服务端前 30 秒，f23 读 Lua 构建身份和交互帧。用户试玩期间保持真实地图独占。

## 规则反馈检查

路径冲突已修至两个部署入口共用解析器。技能 lua-2d-ui-game-build 与 simulator-2d-route 已接快速命令。技能预算检查仍报历史基线超额，本轮只增加短入口与短引用，细节归本复盘。PKC/cmdmon 在 Win11 尚不可用，本轮未运行。
