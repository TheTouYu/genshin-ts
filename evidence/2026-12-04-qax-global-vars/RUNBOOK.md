# C-GLOBAL-VAR PlayerSelf / AvatarSelf 自定义变量声明闭环 — Runbook & 证据

- 日期：2026-12-04（宿主 E:/h/genshin-ts = MSYS /e/h/genshin-ts；本机无 python，一律 Node 24 + tsx）
- 目标地图：1073741852「QAX API 测试台」
- 状态：**宿主侧离线闭环 PASS**（真实 prefab id 已确认、候选 GIL 已生成、只读回读全绿、幂等、回归测试通过）
  **真机验证未做**（见 §10；真实地图 .gil 全程未写入，sha 前后均为 d2c59126…）

## 1. 结论（一句话）

PlayerSelf 的变量声明面 = **玩家模板 prefabId 1086324737**（base prefab 1000000），
AvatarSelf = **角色模板 prefabId 1090519041**（base prefab 1000001）；
两者在 GIL 里都按「模板定义 4.1.8.11 + 全部模板实例容器 5.1.7.11」双写才生效。
候选 GIL 已声明 qax_player_var: int = 7 / qax_avatar_var: int = 9，只读回读得到同名同值
（initialValueWire = 08 07 / 08 09），真实地图未被改动。

## 2. prefab id 确认（命令 + 输出 + 字节/字段位置）

只读扫描脚本：scripts/scan-global-vars.ts、scripts/dump-template-evidence.ts（见文件清单）。

```bash
cd /e/h/genshin-ts
node_modules/.bin/tsx evidence/2026-12-04-qax-global-vars/scripts/scan-global-vars.ts \
  .scratch/qax-global-vars/1073741852-before.gil > evidence/2026-12-04-qax-global-vars/before/scan-before.json
node_modules/.bin/tsx evidence/2026-12-04-qax-global-vars/scripts/dump-template-evidence.ts \
  .scratch/qax-global-vars/1073741852-before.gil \
  evidence/2026-12-04-qax-global-vars/before/template-evidence-before.json
```

输入快照 = 真实地图的只读副本：sha256=d2c59126…，445,133B（source-sha.txt）。

### 2.1 模板定义（root4.1，payload 偏移为十进制，来自 before/template-evidence-before.json）

| 记录 | payload 偏移 | 长度 | f1 prefabId | f2 basePrefabId | 名称证据 |
|---|---|---|---|---|---|
| 4.1[0] | 33 | 205 | **1086324737** | **1000000** | f6.f11 文本 “默认模版”（payload 偏移 51） |
| 4.1[1] | 241 | 978 | **1090519041** | **1000001** | f6.f11 文本 “默认模版(角色编辑)”（payload 偏移 272） |

交叉确认（仓库既有登记，非本轮猜测）：
- src/resources/prefabs.ts：默认模版 → 1086324737（注释 Based on prefabId 1000000）、
  默认模版(角色编辑) → 1090519041（Based on prefabId 1000001）。
- docs/architecture/gil-custom-variables.md §4.2/§4.3：玩家模板 1086324737、角色模板 1090519041 的
  已验证写回路径 = 顶层资源定义 + 明确引用的模板实例容器。
- 本图 root4.1 只有这 2 条记录，不存在其它玩家/角色候选，故 id 无歧义。

### 2.2 模板实例（root5.1）

| 记录 | payload 偏移 | id | f2.f1 defRef | 变量容器 5.1.7.11 |
|---|---|---|---|---|
| 5.1[1] | 1458 | 1086324737 | 1086324737 | 存在（空） |
| 5.1[2] | 1679 | **1090519041** | 1090519041 | 存在（空） |
| 5.1[3] … 5.1[10] | 2673…4220 | 1086324738…1086324745 | 1086324737 | 各 1 个（空） |

即：本图有 **9 个玩家模板实例**（1086324737–1086324745）+ **1 个角色模板实例** 1090519041；
另有 1 条关卡实体 1094713345（defRef 10003004，已有 qax_level_var=42）。
注意与 docs/architecture/gil-custom-variables.md §4.2 的样本（当时 1 个玩家实例）不同——本图是 9 个，
所以写回必须走「扫描全部明确引用实例」的 sync* 路径，不能硬编码数量（本次同步命中 9 + 1）。

## 3. 候选 GIL 生成（--output，不 --write）

配置：scripts/global-vars.gsts.config.ts（target=player / character 各一条，int 初值 7 / 9）。

```bash
cd /e/h/genshin-ts
node_modules/.bin/tsx src/cli/assets_custom_variables.ts \
  --config evidence/2026-12-04-qax-global-vars/scripts/global-vars.gsts.config.ts \
  --gil .scratch/qax-global-vars/1073741852-before.gil \
  --output evidence/2026-12-04-qax-global-vars/candidate-1073741852-global-vars.gil
```

输出（generate-candidate.log）：

```text
operation target=player prefabId=1086324737 changed=1 synchronizedInstances=9
operation target=character prefabId=1090519041 changed=1 synchronizedInstances=1
written=.../candidate-1073741852-global-vars.gil
operations=2 changed=12 synchronizedInstances=10
```

- 候选：candidate-1073741852-global-vars.gil，**445,637B**（+504B），
  sha256 = 1ae776076ccfb3e484f962a0fb8ebe37a735b993a9d7919532a49239e1d382f7
- 增量解释：12 条新变量条目 × 42B = 504B（每条 = 定义 40B + 容器 f1 tag/len 2B：
  模板定义 2 条 + 玩家实例 9 条 + 角色实例 1 条）。
- 真实地图未写：sha256=d2c59126… / 445,133B，source-sha.txt 记录 = 工作前后一致。

## 4. 只读回读验证（候选 GIL）

```bash
cd /e/h/genshin-ts
E=evidence/2026-12-04-qax-global-vars
node_modules/.bin/tsx $E/scripts/verify-global-vars.ts \
  $E/candidate-1073741852-global-vars.gil 1086324737 1090519041 > $E/after/readback-candidate.json
```

结果（after/readback-candidate.json）：

| 位置 | 变量 | 类型 | 值 | initialValueWire |
|---|---|---|---|---|
| 玩家模板定义 4.1.8.11.1（owner 1086324737） | qax_player_var | int(typeCode 3) | **7** | 0807 |
| 玩家实例 ×9（1086324737…1086324745 的 5.1.7.11.1） | qax_player_var | int | **7** | 0807 |
| 角色模板定义 4.1.8.11.1（owner 1090519041） | qax_avatar_var | int(typeCode 3) | **9** | 0809 |
| 角色实例 ×1（1090519041 的 5.1.7.11.1） | qax_avatar_var | int | **9** | 0809 |

仓库既有只读工具交叉验证：

```bash
node_modules/.bin/tsx tools/inspect-gil-custom-variables.ts $E/candidate-...gil qax_player_var 1
# occurrence=1 payloadOffset=232
# fieldPath=4.1.8.11.1.2
# ancestor[1]=path:4.1.8.11 field:11 size:42
# ancestor[2]=path:4.1.8 field:8 ... ancestor[3]=path:4.1 (f1:1086324737 f2:1000000)
node_modules/.bin/tsx tools/scan-gil-custom-variable-candidates.ts $E/candidate-...gil
# count=13：2 条模板定义 + 10 条模板实例 + 1 条关卡变量；int 初值摘要 13={1=varint:7/9/42}
```

## 5. 幂等（二次运行逐字节不变）

```bash
cd /e/h/genshin-ts
node_modules/.bin/tsx src/cli/assets_custom_variables.ts \
  --config evidence/2026-12-04-qax-global-vars/scripts/global-vars.gsts.config.ts \
  --gil evidence/2026-12-04-qax-global-vars/candidate-1073741852-global-vars.gil \
  --output .scratch/qax-global-vars/idempotent-run.gil
# operation ... changed=0 synchronizedInstances=0（两条）
sha256sum candidate...gil idempotent-run.gil   # 两个 sha 相同：1ae77607…
```

## 6. 宿主 CLI 最小改动（供用户单独提交宿主修复）

- 文件：src/cli/assets_custom_variables.ts（改前 git 状态干净，基线 HEAD 4b2e262d）
- 改前 sha256 23d082af… → 改后 b0fc73e9…；diffstat +31 −6（唯一改动文件）
- 改了什么：原来 assets.customVariables 的 target 字段被完全忽略（一律走 prefab 路径、只按
  syncInstances 决定是否同步实例）。现在：
  - target='player' → 模板定义追加后调用 syncPlayerCustomVariableDeclarations（默认同步实例）；
  - target='character' → 调用 syncCharacterCustomVariableDeclarations（默认同步实例）；
  - target='prefab' → 行为保持不变（只有显式 syncInstances:true 才同步）；
  - 新增每操作一行日志 operation target=... prefabId=... changed=... synchronizedInstances=...。
- 完整 diff + 改前副本：host-cli/assets_custom_variables.patch、host-cli/assets_custom_variables.ts.before。
- 用法面（不新增 flag）：继续用 gsts config 的 assets.customVariables[].target；
  --list 读回仍可用（entity id 命中场景实例；模板定义也可通过 --entity <模板id> 在
  「scene entity not found」时降级读模板注册表，行为未改）。
- 若要用 node bin/gsts.mjs assets:custom-variables 需先 npm run build；本轮用
  node_modules/.bin/tsx src/cli/assets_custom_variables.ts ...（免构建，等价入口）。

## 7. 新增回归测试

文件：tests/gil_player_character_custom_variables.ts

```bash
cd /e/h/genshin-ts
# 未声明输入（原始地图快照）→ 期望同步 9 个玩家实例 + 1 个角色实例
node_modules/.bin/tsx tests/gil_player_character_custom_variables.ts \
  .scratch/qax-global-vars/1073741852-before.gil 1086324737 1090519041 9 1
# 已声明输入（候选 GIL）→ 幂等输入，同步计数 0
node_modules/.bin/tsx tests/gil_player_character_custom_variables.ts \
  evidence/2026-12-04-qax-global-vars/candidate-1073741852-global-vars.gil 1086324737 1090519041 9 1
```

两种输入均 exit=0；断言覆盖：模板定义回读 7/9、9+1 个实例容器回读 7/9、二次运行 changed=[] 且
同步 0 且文件 sha 不变、源文件 sha 不变。输出存档：test/test-on-pristine-map.txt、
test/test-on-candidate-idempotent.txt。

## 8. 客户端 Lua 断言片段

client-lua-global-var-assert.lua：qax_global_var_probe() 读三个作用域并打印
[qax-test] case=game.method.GetGlobalCustomVariableValue pass=1 expect=level=42_player=7_avatar=9 actual=...
（符合 qianxing/lua/tests/API-TEST-CONTRACT.md §3）。game-forge 侧 suite/manifest/capabilities 的
最小改动建议见 gameforge-integration.md（只给建议，未改 game-forge 仓库）。

## 9. 写入真实地图（安全窗口，Lead 执行；本轮未执行）

```bash
cd /e/h/genshin-ts
MAP=/c/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741852/1073741852.gil
E=evidence/2026-12-04-qax-global-vars
sha256sum "$MAP"                      # 必须 = d2c59126…（若不等说明编辑器差分已改图，重取基线）
cp "$MAP" "$MAP.bak.$(date +%Y%m%dT%H%M%S)"     # 回滚点
cp "$E/candidate-1073741852-global-vars.gil" "$MAP"
sha256sum "$MAP"                      # 必须 = 1ae77607…
node_modules/.bin/tsx "$E/scripts/verify-global-vars.ts" "$MAP" 1086324737 1090519041  # 回读
```

回滚：用备份覆盖回 $MAP，核对 sha256 = d2c59126…。
注意：候选写入是**文件级整体替换**；写入前须关编辑器/关闭试玩，写完重开地图，避免编辑器内存旧副本回写覆盖。
（等价替代：用宿主 CLI 的 --write 走自动备份，命令见 §6 / gameforge-integration.md §1。）

## 10. 仍缺的真机验证项（不真机不算 supported）

1. 试玩后 f23 客户端 Lua 日志出现 pass=1（三个值 42/7/9），即 PlayerSelf / AvatarSelf 真机可读；
2. 编辑器自定义变量面板可见 qax_player_var=7 / qax_avatar_var=9（验证「实例同步」在编辑器侧生效）；
3. 编辑器重保存地图后变量保留（编辑器可能重排 wire；若保留失败，取重存快照做差分）；
4. 服务端写 PlayerSelf/AvatarSelf 后客户端读变化——本轮只做声明面；
5. 多玩家场景下 PlayerSelf 是否按视角玩家各自读取（单机测试床无法区分，需多人或换视角）。

## 11. 证据文件清单

| 文件 | 说明 |
|---|---|
| candidate-1073741852-global-vars.gil | 候选 GIL（445,637B，sha256 1ae77607…） |
| source-sha.txt | 真实地图工作前后 sha（均为 d2c59126…，未写入） |
| generate-candidate.log | 候选生成输出（changed=12 / sync=10） |
| before/scan-before.json | 原图 root4/root5 概览（模板 id / defRef / 变量） |
| before/template-evidence-before.json | 原图 wire 证据（偏移/字段树/容器路径） |
| after/readback-candidate.json | 候选回读（定义 + 9/1 实例，值 7/9） |
| after/scan-global-vars-candidate.json | 候选 root4/root5 变量概览 |
| after/scan-candidates-candidate.json | 仓库只读扫描工具输出（count=13） |
| after/inspect-qax_player_var.txt / inspect-qax_avatar_var.txt | 字段路径证据（4.1.8.11.1.2） |
| test/*.txt | 回归测试两种输入的输出 |
| host-cli/* | 宿主 CLI 改动（patch + 改前文件 + sha 记录） |
| scripts/*.ts | 可复现扫描/证据/回读/配置脚本 |
| client-lua-global-var-assert.lua | 客户端 Lua 断言片段 |
| gameforge-integration.md | game-forge suite/manifest/capabilities 集成建议 |
| SHA256SUMS | 本目录文件校验和 |

## 12. 复现命令一览

```bash
cd /e/h/genshin-ts
# 0) 从真实地图取只读快照（编辑器差分期间也可只读）
cp "/c/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741852/1073741852.gil" \
  .scratch/qax-global-vars/1073741852-before.gil
# 1) 扫描模板 id + wire 证据（§2）
# 2) 生成候选（§3）
# 3) 回读（§4）、幂等（§5）、回归测试（§7）
# 4) 全部命令的 cwd 都是 /e/h/genshin-ts；tsx = node_modules/.bin/tsx
```

## 13. 风险 / 环境注记

- 真实地图当前随时可能被编辑器差分改写（本轮读取时 sha 仍是 d2c59126…）；
  写候选前必须重新核对 sha，否则候选基于旧状态会覆盖编辑器新改动。
- 模板实例数量是地图事实（本图 9+1）；换图后 sync* 命中数会变，回归测试的期望实例数参数是
  本图专用（不传则只断言 >=1）。
- 环境注记（非本任务引入）：另一并行代理把文件误写到 C:/e/h/genshin-ts/.scratch/
  （MSYS 路径当 Windows 盘符路径解析），其中 client-template-probe.mts 不是本任务产物；
  本任务已把自己的误写文件清掉。
- 编译门：本轮改动的两个 TS 文件用聚焦 tsc 验证 0 错误（host-cli/typecheck-focused.txt）。
  整仓 `npm run build` 当前失败，但错误来自**与本任务无关的未提交目录**
  `examples/tetris-production/src/`（TS2339 `tetris_settle` 不存在）；构建脚本按设计已丢弃增量态、
  dist 保持上次成功构建。等该无关错误清掉后 `npm run build` 即可作为完整门。
