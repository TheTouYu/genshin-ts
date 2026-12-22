# 提前退出与关卡结算

## 按每次进场计时的离线候选

在 `workspace/tetris` 运行。首个输入须为项目 `.scratch` 下的 v10.16 结构原件。第二项使用尚未创建的目录。末项指定与原件中 A、B 对应的冻结构建，省略时取 `.scratch/release1016-wall-637e`。先做这一组，再在候选上追加音乐存档扩展，合并后的地图用同一验图命令核对。

```powershell
$dir = '.scratch/early-exit-local'
node server-v14/tools/early-exit/candidate.mjs .scratch/heart-637e/base.gil $dir --defer .scratch/release1016-wall-637e
node server-v14/tools/early-exit/verify.mjs "$dir/candidate.gil" $dir
node qxqy/run-l0.mjs stage_settle
node qxqy/v14-entry.mjs --quick --suite=settle --out="$dir/simulator"
```

用 `summary.json`、`checks.txt` 和 `ir-tests.txt` 确认整条命令结束。工具在隔离目录做 `--noinject` 构建，仅取新 C。输出目录顶层保留原 A、带存档的 B 和新 C 的 IR/GIA。合并其他改动后以 `node server-v14/tools/early-exit/verify.mjs <合并候选.gil> <原输出目录>` 比对两图完整记录和全部引脚。示例基线的实测变化如下。

| 图 | 旧版节点 / 执行边 / 数据边 | 新版节点 / 执行边 / 数据边 | 核验点 |
|---|---|---|---|
| 结算 1073741825 | 124 / 89 / 89 | 115 / 81 / 81 | 启动先清 armed，撤掉初值和两处全员写胜利。3+58 秒只开一次主动结算门。门前信号记 `settle-early` 即止，门后 `settle-accepted` 才调用结算。 |
| 时钟 1073741828 | 572 / 252 / 692 | 617 / 268 / 746 | 创建时采首批玩家，现有每秒在线遍历记录后加入者。按在线位和玩家 GUID 复核身份，经过 61 个游戏整秒才为本人写一次合法退出与胜利。 |

同秒补拍不会累加时长。若关卡初始化时尚无玩家，或后来加入，计时从首次观察到本人开始。没有观察到离线且同一 GUID 在两拍间离开又返回，现有在线采样不能区分。所有人主动同意的投票仍由客户端管理。发出信号后五秒仍留在关卡，则允许重新确认，不能自动重发。

[官方关卡结算指南](https://act.mihoyo.com/ys/ugc/tutorial/detail/mhx1du08nhwo)区分退出合法性与结算状态。客户端工程的结算枚举只含 4100 未定、4101 胜利、4102 失败。4103 仅用于段位的逃跑状态，[官方竞技段位指南](https://act.mihoyo.com/ys/ugc/tutorial/detail/mhf45sisuup8)列有扣分情形。候选在期限内保持平台初始状态，既不写未定，也不强制逃跑。系统菜单直退后的“未完成”字样和外围系统是否计完成需要真机确认。

旧版日志 3781、3782 的 f22 均在第 3 秒启动，第 60、117 秒打印 `tetris-grace-victory`。两份均有主动结算，无提前直退画面。新版重点查本人首次入场后的第 60 秒是否仍无 `tetris-player-victory`，以及第 61 秒后下一个可用时钟拍是否只为到期玩家打印一次。另查晚加入、重进、多人主动结算与首次保存后图记录。

## 历史两常量修订

从 `workspace/tetris` 运行。输入为项目 `.scratch` 下的地图副本，输出目录的父目录须已存在。每次用新目录。工具依赖主仓已构建的 `dist`、`tsx` 和 Python 包装器，不写现役地图。复跑示例使用本轮冻结的原件。

```powershell
node server-v14/tools/early-exit/candidate.mjs .scratch/preflight-art/preflight-input.gil .scratch/preflight-art/replay
lua53 tests-lua/stage_settle_test.lua
```

只改结算图 `1073741825` 的两处输入。n14 保持允许合法退出，n15 从失败 4102 调为[未定 4100](https://act.mihoyo.com/ys/ugc/tutorial/detail/mhx1du08nhwo)。n3 启动延迟 3 秒，启动分支结束后 n23 才开启循环定时器。n22 的周期从 55 秒调为 57 秒，按房间时钟计算，首次自动设为胜利从第 58 秒延至第 60 秒，此后每 57 秒再设一次。此操作不结束关卡。

以脚本成功退出并生成 `summary.json` 为准。查看同目录的 `before.json`、`after.json`、`readback.txt` 和 `checks.txt`。本轮 `.scratch/preflight-art/n57` 回读的 124 个节点中，只有上述两个常量变化。全文件仅差两字节，89 条执行边、89 条数据边、另三图和 41 个复合记录未变。重复应用会拒绝生成候选。合入其他改动后，按[写回流程](../../INJECT.md)重新锁定原件并核验完整候选。

客户端测试只覆盖 60 秒门槛、二次确认和整房同意。真机还要看 60 秒前从系统菜单退出时的实际文案，以及 f22 的 `tetris-grace-victory` 是否先于 `settle-victory`。若客户端确认与服务器计时同拍，`armed` 还没置位时，原有 `settle-early` 分支仍可结束整房。此次未改该分支与跨局变量复位逻辑。晚加入者沿用房间计时，官方界面是否显示“未完成”须实测。
