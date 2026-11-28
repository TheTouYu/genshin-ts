# 发送客户端脚本信号（`f.sendSignalToClientScript`）fixture

状态：已验证（结构层：`.gs.ts` / IR / GIA 三阶段一致 + decode 核对 wire）
来源：真实 GIA 差分（用户 2026-11-29 在地图 1073741826 手工建的两个孤立节点）+ 目标地图
1073741834 的信号注册表读回。

## 为什么不在 `gsts.test.config.ts` 主入口里

Stage 3 编码信号节点时必须拿到**目标地图的信号注册表**（`inject` 配置里的地图 GIL），否则
`finalizeSignalEncoding` 抛 `[error] signal registry is required when encoding signal nodes`，
`assertRegisteredSchema` 抛 `[error] signal is not registered in target map: …`。本 fixture 因此
自带 `gsts.config.ts`（`inject` 指向地图 1073741834，仅用于**读**注册表），并在主配置里整体排除。

## 跑法（一律 `--noinject`，只读，不写地图）

```powershell
$env:TSX_TSCONFIG_PATH='H:/@home/h/genshin-ts/tsconfig.tsx.json'
$env:ESBUILD_BINARY_PATH='C:/Users/Administrator/AppData/Local/Temp/genshin-ts-win-deploy/package/esbuild.exe'

# 1) 编译（产物落在仓库根的 .scratch/client-script-signal/dist，不进 tests/）
node dist/src/cli/gsts.js --config tests/client_script_signal/gsts.config.ts --noinject

# 2) 解码核对 wire
node node_modules/tsx/dist/cli.cjs tools/decode-gia.ts `
  .scratch/client-script-signal/dist/graph.gia -o .scratch/client-script-signal/dist/graph.dec.json
```

> 本机 `node_modules/.bin/tsx.cmd` 不存在（只有无扩展名的 POSIX shim），`npx tsx` / `npm run gen`
> 会报 `'tsx' is not recognized`；用 `node node_modules/tsx/dist/cli.cjs <script>` 代替。
> PowerShell 下 stderr 的 `[warn]` 会被当成 NativeCommandError 打印 `[exit code: 1]`，
> 用 `--noinject 2>$null; $LASTEXITCODE` 才看到真实退出码。

## 已验证的 wire（2026-11-29，decode-gia 读数）

节点结构路径：`.graph.graph.inner.graph.nodes[]`（注意 `nodeIndex` 不是数组下标）。

| 调用 | genericId/concreteId nodeId | signalVersion | pins（`i1.kind` / `compositePinIndex`） |
| --- | --- | --- | --- |
| `sendSignalToClientScript(Settle, who, 2n)` | **1610612737** | **5** | InParam 0 → cpi **6**（目标玩家，entity，来自 `getSelfEntity` 连线）；InParam 1 → cpi **7**（int 2）；OutFlow → cpi **2**；ClientExecNode → cpi **4**，value=`tetris_settle` |
| `sendSignalToClientScript(Ach, who, +1, -1, 0)` | **1610612738** | **3** | InParam cpi **6,7,8,9**（4 个）；OutFlow 2；ClientExecNode cpi 4，value=`tetris_ach` |
| `sendSignal(Settle, 3n)`（对照基线） | 1610612741 | 5 | InParam cpi **68**；ClientExecNode cpi **43**（均来自注册表 `encoding`） |

- `signalVersion` 取注册表条目版本（同一张图上 5 / 3 / 3 并存），**不能**写死 5。
- 目标玩家固定 pin 6、信号参数从 7 起；这是与「发送信号」（InFlow 3 / OutFlow 5 / ClientExec 7 /
  参数 12+）**完全不同的一套脚位**，见 `src/compiler/ir_to_gia_transform/build_signal_definition.ts`
  的 `CLIENT_SCRIPT_SIGNAL_PIN_INDEX`。
- 信号节点**不物化 InFlow pin**：exec 入边编码在上游 OutFlow pin 的 `connects`
  （`{id:<目标 nodeIndex>, connect:{kind:1,index:0}, connect2:{同}}`）。既有 `send_signal` 同样如此。
- `root.graph.relatedIds` 含三套 id（1610612741/2742/2737 与 2744/2745/2738），即注册期写入的
  send / monitor / **clientScript** 定义；编译器仍只发射 send/monitor/server 三件套定义
  （第四份由 `gsts assets:signals register/update` 在注册期写进地图）。
