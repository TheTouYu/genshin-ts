# server-v14 服务端图部署与回读记录

> 状态：A/B 双图已写入地图 1073741834；自动结构核验通过，游戏内行为待验证
> 来源：2026-12-14 CLI 注入后的真实 GIL 回读与自动测试
> 最近校验：2026-12-14
> 适用范围：仅本项目地图 1073741834、UID 110170759

## 当前实图状态

- 提交 `03c71a37` 在大厅 A 图的「本局后加入」响应中增加 `soloMask` 条件：仍在单机的玩家不预写入 `pendingJoinMask`。B 对局图逻辑未变。
- 地图 1073741834，挂载实体 1094713345。A / 1073741827：1997 IR 节点、128 vars、902 flow、1710 data，哈希 `5fcc432b79eec1821515fe1be67565972189e7ef0ea440a1ee3e0f1e9b7c622b`；B / 1073741826：502 节点、37 vars、231 flow、466 data，哈希 `2a1a29d7cbca913290b7771eef64338fa1f77a0f80d9f392d19d4ff9ea88f611`。A 仅距 2000 IR 节点门限 3 个；编辑器展开数未知。
- 实图客户端为 `BUILD_TAG v6.89 · 12-14 20:12 3d0b5a65`，模块指纹 `a5a7834a`。图补丁未修改客户端文件。
- 当前 Save 与 Temp SHA256 相同：`7a93e8227d04af1a61f5b4d0166b192f339b0ac7dd44b6d3be5aa261f48d40c9`。
- 写入前的 Save、Temp 哈希均为 `b72592445b72fd079013c77c42be5f4053e780afd2c68da753c096531158364b`。备份位于 `.scratch/v14-release/backup-before-03c71a37/`，包括 `original.gil`、`temp.gil` 和 75 个外置文件；外置文件的相对路径及 SHA256 与原目录一致。

## 编译与自动结构门

从 `workspace/tetris` 目录运行：

```powershell
node ../../dist/src/cli/gsts.js --config server-v14/gsts.config.ts --noinject
node server-v14/tools/verify-graph.mjs
node server-v14/tools/room-model.test.mjs
node qxqy/run-l0.mjs
```

本轮结果分别为图 130/130、服务端模型 85/85、完整 L0 67/67。`verify-graph.mjs` 从候补分支条件读取 `soloMask` 位检验，并沿 true 执行边确认 `pendingJoinMask` 写点。模型断言预约单机不因房主开局而入场，结束后按下一局入场。

## 下一次受控重写流程

1. 先确认地图 UID、map ID 和现役图；如目标地图或工程状态与此记录不同，停止并重新核对。读取当前 Save/Temp 哈希并建立新的时间戳备份；不要复用本轮旧备份。

2. 将真实 Save、Temp 和完整 `external_lua_file` 复制到独立候选目录。设置 `GSTS_BEYOND_LOCAL_ROOT` 指向候选，再运行编译/注入 CLI；确认两图注入成功。运行 `v14-readback.mjs <candidate.gil> <real-save.gil> <real-temp.gil> <device-package>` 对比逻辑图、图结构、挂载、脚本与成就。候选通过之前不得写现役 Save。

3. 写入前重读现役文件哈希，只有与刚建的备份吻合才继续。按照工程 `AGENTS.md` 的真实地图写入授权执行：`node ../../dist/src/cli/gsts.js --config server-v14/gsts.config.ts`。确认 A 与 B 注入均成功后，把 Save 复制至 Temp，并检查二者 SHA256 一致。

4. 再对真实 Save/Temp 运行 `v14-readback.mjs`，并用 CLI mounts list 回读挂载；核对两图完整执行边/数据边、源码字节、`main_1/main_2`、75 个外置文件、成就与挂载。更新本文件和 HANDOFF 中的哈希及备份路径。

5. 图结构或注入通过只证明结构，不证明玩法。等新游戏 `.gia` 后按 `AGENTS.md` 检查 f22 首 30 秒、f23 客户端版本，再做单机预约、八人多人和成就的真机验收。最新可用的 3737 日志是 v6.88，不能为 v6.89 或本图补丁作证。