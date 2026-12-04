# evidence · 2026-12-04-qax-server-signal（task-1，C-SERVER-SIGNAL 最小服务端图）

结论/命令/风险见同目录 [RESULT.md](RESULT.md)。本文件只做证据索引。

## raw/

| 文件 | 内容 | 生成命令 |
| --- | --- | --- |
| `compile.log` | 编译 stdout/stderr（--noinject） | `node bin/gsts.mjs -c tests/qax_server_signal/gsts.config.ts --noinject` |
| `graph.gia` | 编译产物 GIA（4,208 B） | 同上 |
| `graph.dec.json` | GIA decode 结果（48,689 B） | `node_modules/.bin/tsx tools/decode-gia.ts .scratch/qax-server-signal/dist/graph.gia -o <此文件>` |
| `wire-table.md` | decode wire 核对表（逐节点 genericId/signalVersion/pins） | `.scratch/qax-server-signal/work/make-wire-table.mjs` |
| `preflight-live.json` | 活图只读 preflight（sha/图数/下一 id/信号 schema） | `node_modules/.bin/tsx tests/qax_server_signal/tools/preflight.mts` |
| `sha-chain.txt` | step0..step3 + 活图 sha256 | `sha256sum .scratch/qax-server-signal/work/step*.gil <活图>` |
| `diff-step0-step3.json` | 活图副本 vs 候选成品 的图/复合 diff | `node_modules/.bin/tsx tools/diff-gil-files.ts step0 step3` |
| `mounts-step3.txt` | 候选成品挂载调查 | `node bin/gsts.mjs assets:mounts list --gil step3-mounted.gil` |
| `graph-read-step3.txt` | 候选成品 GIL 侧节点回读 | `node bin/gsts.mjs assets:node-graphs read --gil step3-mounted.gil --graph 1073741825` |
| `signals-step3.txt` | 候选成品信号注册表 | `node bin/gsts.mjs assets:signals inspect --gil step3-mounted.gil` |
| `validate-step3.txt` | 候选成品图校验（R<T> concreteId/pin 一致） | `node bin/gsts.mjs assets:node-graphs validate --gil step3-mounted.gil` |
| `gia-nondeterminism.txt` | GIA 构建字节不可复现的实测（只有 position 抖动） | 两次同源重编对比 |
| `candidate-1073741852-qax-server-signal.gil` | 候选成品（= step3，实体层已挂载） | 见 tests/qax_server_signal/README.md §4 |

## 复跑提示

- 所有候选链中间产物在 `E:/h/genshin-ts/.scratch/qax-server-signal/work/`（step0..step3）。
- 重跑候选链前先删旧的 `step1/step2/step3`（各命令都拒绝覆盖已存在输出）。
- 活图 1073741852 在本轮结束时 sha 仍为 `d2c591266eff7cf6cb58fc38dbea51f76bf69e829b46370868c937b24b8a09ad`（未写）。
