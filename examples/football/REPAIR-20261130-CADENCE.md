<!-- doc-type: H · status: active · updated: 2026-11-30 -->
# 足球发送与服务端渲染降频（票31）

> doc-type: H · status: active · updated: 2026-11-30

已把地图1073741827「真实足球v3」改为客户端物理保持15Hz，常规状态包平均每0.18秒一次，服务端真实倒计时`fb_rtick`为0.18秒；运动器段长`fb_rdur`为0.22秒。整数相位每拍累加10/27，270拍发100个常规包，2/3拍交替，避免15Hz不能整除0.18秒造成长期漂移。静止心跳约1秒，初始化、reset和goal即时发送。

写前Save/Temp SHA均为`8a2bc3858d8004a0c87a6f538009ea3dedd466d29d1d3a86b231fea2935d0880`（1,106,095B）；写后均为`a9e61675d65af746e5d53f368b7b4c7197467d67b41781851448948a01d6512b`（1,116,610B）。原件备份于地图目录`.gsts/backups/football-cadence-2026-11-29T18-05-28-597Z/`。

## 已验证

- `npm run build`成功；kit-loop与kit-render分别单进程`--noinject`编译。
- 候选与实际地图独立读回：loop/listen/render/force/panel分别1618/414/103/461/108节点，技能变量40项，球物理`fb_dt=1/15`、`fb_rfreq=.18`、`fb_rdur=.22`，真实root12=.18；header/guard/变量pin/复合引用/Save-Temp一致通过。
- 生产loop图的离线执行38个场景通过。节拍场景覆盖270个物理拍、100个常规包、2/3拍发送间隔、90拍静止心跳5包、reset/goal即时包；最大单拍执行249，低于3000帧预算。

## 尚未验证与游戏内确认

实际游戏的发送/接收/服务端运动器频率、服务端日志负载、画面流畅度和端到端延迟仍待取证；3539中GUID=0查询参数诊断423次的问题不在本票修复范围。

请重载地图后PC＋手机合测，并全程打开完整服务端日志。预期正常运动状态约0.18秒发送一次、render计时器约0.18秒续拍，初始化/reset/goal即时响应。若仍出现参数报错、球明显停顿或显示包间隔不符合节拍，就保留日志按3539报告拆输入→处理→渲染链路复查。

部署SHA、结构回读与逐文件备份路径见[部署清单](evidence/cadence-20261130/deployment-manifest.json)；详细三栏判据见[票31](../../.scratch/football-v2/issues/31-football-cadence.md)。
