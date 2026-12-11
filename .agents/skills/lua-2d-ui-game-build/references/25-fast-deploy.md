# 方块大战快速部署

常规 Lua 反馈在 workspace/tetris 执行 `node qxqy/deploy-quick.mjs`。一次构建、差量 CLI 更新、55 份源码回读、挂载和 Save/Temp 校验、网页重新加载。实测 7.92 秒，目标 60 秒。

服务端图改动走 `deploy-mp-t14.mjs --yes`。路径、证据、故障处理见仓库 `workspace/tetris/docs/retro-20261211-deploy-latency.md`，部署后日志另验。
