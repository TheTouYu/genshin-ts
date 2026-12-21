# 提前退出与关卡结算

从 `workspace/tetris` 运行。输入为项目 `.scratch` 下的地图副本，输出目录的父目录须已存在。每次用新目录。工具依赖主仓已构建的 `dist`、`tsx` 和 Python 包装器，不写现役地图。复跑示例使用本轮冻结的原件。

```powershell
node server-v14/tools/early-exit/candidate.mjs .scratch/preflight-art/preflight-input.gil .scratch/preflight-art/replay
lua53 tests-lua/stage_settle_test.lua
```

只改结算图 `1073741825` 的两处输入。n14 保持允许合法退出，n15 从失败 4102 调为[未定 4100](https://act.mihoyo.com/ys/ugc/tutorial/detail/mhx1du08nhwo)。n3 启动延迟 3 秒，启动分支结束后 n23 才开启循环定时器。n22 的周期从 55 秒调为 57 秒，按房间时钟计算，首次自动设为胜利从第 58 秒延至第 60 秒，此后每 57 秒再设一次。此操作不结束关卡。

以脚本成功退出并生成 `summary.json` 为准。查看同目录的 `before.json`、`after.json`、`readback.txt` 和 `checks.txt`。本轮 `.scratch/preflight-art/n57` 回读的 124 个节点中，只有上述两个常量变化。全文件仅差两字节，89 条执行边、89 条数据边、另三图和 41 个复合记录未变。重复应用会拒绝生成候选。合入其他改动后，按[写回流程](../../INJECT.md)重新锁定原件并核验完整候选。

客户端测试只覆盖 60 秒门槛、二次确认和整房同意。真机还要看 60 秒前从系统菜单退出时的实际文案，以及 f22 的 `tetris-grace-victory` 是否先于 `settle-victory`。若客户端确认与服务器计时同拍，`armed` 还没置位时，原有 `settle-early` 分支仍可结束整房。此次未改该分支与跨局变量复位逻辑。晚加入者沿用房间计时，官方界面是否显示“未完成”须实测。
