# C-GLOBAL-VAR 集成指引（game-forge 侧，Lead 执行；本文件只给建议，未改 game-forge 仓库）

状态：宿主侧前置能力已备好（玩家/角色模板自定义变量声明 + 候选 GIL + 离线回读全绿）。
真机未跑。以下是把 C-GLOBAL-VAR 从 partial 转 supported 需要的最小改动清单。

证据根目录：`E:/h/genshin-ts/evidence/2026-12-04-qax-global-vars/`
候选 GIL：`candidate-1073741852-global-vars.gil`（sha256 `1ae77607…`，445,637B）
测试床地图：`1073741852`（原图 sha256 `d2c59126…`，445,133B，未写入）

## 0. 变量约定

| 作用域（客户端 Enum） | 声明位置 | 变量名 | 类型 | 初始值 |
|---|---|---|---|---|
| `Enum.CustomVariableEntityType.PlayerSelf` | 玩家模板 prefabId `1086324737`（base 1000000） | `qax_player_var` | int | 7 |
| `Enum.CustomVariableEntityType.AvatarSelf` | 角色模板 prefabId `1090519041`（base 1000001） | `qax_avatar_var` | int | 9 |
| `Enum.CustomVariableEntityType.Level` | 关卡实体（原有） | `qax_level_var` | int | 42 |

## 1. 候选 GIL → 真实地图（安全窗口，宿主侧命令）

原图不覆盖、先备份；写入用宿主 CLI（会自动备份到 `Save_Level/.gsts/backups/`）。
**注意：写前确认编辑器差分窗口关闭；写后编辑器如仍开着，需重开地图或让编辑器重新加载。**
也提供纯文件级回滚：

```bash
cd /e/h/genshin-ts
MAP=/c/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741852/1073741852.gil
E=evidence/2026-12-04-qax-global-vars

# 1) 先记录当前 sha（必须 = d2c59126… 才说明地图仍是未声明状态）
sha256sum "$MAP"

# 2) 手工备份（双保险；CLI --write 也会写一份 .gsts/backups）
cp "$MAP" "$MAP.bak.$(date +%Y%m%dT%H%M%S)"

# 3) 用候选 GIL 覆盖（推荐做法 A：纯文件替换；不触碰 Temp，若编辑器在开会写丢，务必先关编辑器）
cp "$E/candidate-1073741852-global-vars.gil" "$MAP"

# 做法 B（等价，走宿主 CLI + 自动备份；--config 需要 tsx 直跑或先 npm run build 后用 bin/gsts.mjs）
# node_modules/.bin/tsx src/cli/assets_custom_variables.ts \
#   --config "$E/scripts/global-vars.gsts.config.ts" --map-id 1073741852 --write

# 4) 回读校验（只读）
node_modules/.bin/tsx "$E/scripts/verify-global-vars.ts" "$MAP" 1086324737 1090519041
```

回滚：把 `.bak.<stamp>` 覆盖回 `$MAP` 并核对 sha256 = `d2c59126…`。

## 2. `qianxing/lua/tests/api-behaviors.mjs`（GetGlobalCustomVariableValue behavior）

现状（只测 Level）：
```js
G('GetGlobalCustomVariableValue',
  "  local v = game.GetGlobalCustomVariableValue(T.enum('CustomVariableEntityType.Level'), 'qax_level_var')\n" +
  "  if v == nil then return 'skip', 'cap:C-GLOBAL-VAR' end\n" +
  "  return v == 42, 'v=' .. bh_s(v)\n")
```
建议改为三作用域同测（不再因为 Player/Avatar 未声明就整体 skip；Level 已真机验证，缺失应 FAIL）：
```js
G('GetGlobalCustomVariableValue',
  "  local lv = game.GetGlobalCustomVariableValue(T.enum('CustomVariableEntityType.Level'), 'qax_level_var')\n" +
  "  local pv = game.GetGlobalCustomVariableValue(T.enum('CustomVariableEntityType.PlayerSelf'), 'qax_player_var')\n" +
  "  local av = game.GetGlobalCustomVariableValue(T.enum('CustomVariableEntityType.AvatarSelf'), 'qax_avatar_var')\n" +
  "  if lv == nil and pv == nil and av == nil then return 'skip', 'cap:C-GLOBAL-VAR' end\n" +
  "  local ok = lv == 42 and pv == 7 and av == 9\n" +
  "  return ok, 'level=' .. bh_s(lv) .. '_player=' .. bh_s(pv) .. '_avatar=' .. bh_s(av)\n")
```

`Script.method.RegisterCustomVariableChangedHandler` / `UnregisterCustomVariableChangedHandler` 的 behavior
当前注册的是 Level 变量；建议加一条 PlayerSelf 注册（直接可用，无需服务端写入）：
```js
"  local cb = function(entityType, varName) end\n" +
"  local ok = pcall(function() script:RegisterCustomVariableChangedHandler(T.enum('CustomVariableEntityType.PlayerSelf'), 'qax_player_var', cb) end)\n" +
"  pcall(function() script:UnregisterCustomVariableChangedHandler(T.enum('CustomVariableEntityType.PlayerSelf'), 'qax_player_var') end)\n" +
"  return ok, 'player_scope=' .. bh_bool(ok)\n"
```

## 3. `qianxing/lua/tests/api-sim.mjs`（模拟器闸，让 sim 也能出 PASS 而不是 skip）

1) `FALLBACK_TESTBED.customVariables` 增加两条：
```js
customVariables: [
  { scope: "Level", name: "qax_level_var", type: "int", value: 42 },
  { scope: "PlayerSelf", name: "qax_player_var", type: "int", value: 7 },
  { scope: "AvatarSelf", name: "qax_avatar_var", type: "int", value: 9 },
],
```
2) 在 `const rt = runtime.createRuntime({...})` 之后加：
```js
for (const variable of testbed.customVariables || []) {
  if (variable && variable.name && variable.scope) rt.setVar(variable.scope, variable.name, variable.value);
}
```
（模拟器 `runtime.js` 的 `getVar/setVar` 已支持任意 `CustomVariableEntityType` 名，见 `LuaRuntime.serverVars`。）

## 4. `qianxing/lua/tests/api-testbed.json`（真机 manifest）

`customVariables` 增加：
```json
{ "scope": "PlayerSelf", "name": "qax_player_var", "type": "int", "value": 7 },
{ "scope": "AvatarSelf", "name": "qax_avatar_var", "type": "int", "value": 9 }
```

## 5. `qianxing/lua/tests/api-testbed.mjs`（adoption 规划）

现在非 Level scope 直接 `not-applicable`（第 260 行附近）。建议改为：
- 读宿主 `assets:custom-variables`（本轮已补 player/character target）校验声明：
  ```
  node_modules/.bin/tsx src/cli/assets_custom_variables.ts --config <evidence>/scripts/global-vars.gsts.config.ts --map-id <mapId> --write
  ```
- 或者仅做声明校验（只读 verify 脚本 `scripts/verify-global-vars.ts`），把 status 记为 `present`/`missing`，
  不再固定 `not-applicable`。

## 6. `qianxing/lua/tests/api-capabilities.json`（C-GLOBAL-VAR 台账）

建议（真机 PASS 后再提交为 supported）：
```json
{
  "id": "C-GLOBAL-VAR",
  "status": "supported",
  "precondition": "Level: qax_level_var=42（已验）；PlayerSelf: 玩家模板 1086324737 qax_player_var=7；AvatarSelf: 角色模板 1090519041 qax_avatar_var=9（模板定义 4.1.8.11 + 全部实例 5.1.7.11，候选 GIL sha256 1ae77607…）",
  "evidence": [
    "宿主证据 E:/h/genshin-ts/evidence/2026-12-04-qax-global-vars/（候选 GIL + 只读回读 + 测试）",
    "真机 3611：game.method.GetGlobalCustomVariableValue pass=1（Level 42）",
    "真机 <新日志>：PlayerSelf=7 / AvatarSelf=9 PASS"
  ],
  "plan": "host wire 与候选已备；待真机一次试玩确认 PlayerSelf/AvatarSelf。"
}
```

## 7. 真机验收清单（Lead 执行）

1. 安全窗口把候选写入地图 1073741852（见 §1），sha256 核对 `1ae77607…`。
2. 把 `client-lua-global-var-assert.lua` 的 `qax_global_var_probe()` 内联进补丁脚本（或 Lead 的 suite），登记并挂载。
3. 试玩，取 f23 客户端 Lua 通道日志，grep：
   `[qax-test] case=game.method.GetGlobalCustomVariableValue pass=1 expect=level=42_player=7_avatar=9 actual=level=42_player=7_avatar=9`
4. 编辑器侧确认：玩家模板「默认模版」/角色模板「默认模版(角色编辑)」的自定义变量面板里出现
   `qax_player_var=7` / `qax_avatar_var=9`（这是「实例同步」是否生效的直接证据）。
5. 重保存一次地图，确认变量保留（编辑器保存后的 wire 可能与 CLI 写法不同；若保留失败，把重存快照发回做差分）。
