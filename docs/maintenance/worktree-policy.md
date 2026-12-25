# 游戏项目和共享宿主的工作树维护规范

> 状态：当前推荐
> 最近校验：2026-12-26
> 适用范围：genshin-ts、各游戏使用的本机工具链、Windows 工作树
> doc-type: A
> status: active
> updated: 2026-12-26

## 开工与交付

主目录保留在 `master` 并跟踪 `origin/master`。游戏项目的技能链接、构建命令和编辑器可能直接读取这里的文件。先检查 `git worktree list`、`git status -sb`、`git branch -vv`。有正在开发的工作树时保留其分支、索引、未提交改动和依赖目录。

1. 经用户授权后从最新主线用 `git worktree add -b fix/<任务> ../genshin-ts-wt/<任务> master` 建独立目录。每个任务独占分支、输出和增量缓存。已在使用的工作树不切分支。旧版 Windows 无法检出时，从已修复的提交建立新目录。
2. 游戏玩法和素材由游戏项目维护。主仓收通用工具、可复用技能、可回归的最小样本及仍在主仓维护的游戏。跨项目能力提取时，保留原始出处、失败复现和验证入口。
3. 逐项暂存，检查 `git diff --cached --check` 和 `node scripts/check-windows-paths.mjs`。后者检查整个索引，包括大小写、非法字符、设备名、尾点和尾空格。提交钩子源码已接入，已有独立副本的钩子按仓库安装流程更新。合入前用 Windows 全量检出核实。
4. 在隔离目录验证，核对主目录没有并发修改和暂存内容，取得合并与推送授权后快进合并。遇到远端前进先重新核对差异，保留原历史。用普通 push 明确指定 master。最终检查 `git status --porcelain=v1 -uall` 无输出，`git ls-remote origin refs/heads/master` 与本地一致。
5. 其他项目仍在开发时，只更新本任务涉及的能力。先对比使用方路径和入口，再安排构建产物切换。禁止用清空共享 dist、全仓清理、隐藏已跟踪文件状态的方法验收。

## 构建与回归

- `npm run test:host` 覆盖路径、构建回滚和模拟器脚本导入。内置最小整合包保留原 UI 结构并替换为短测试脚本。缺失必要样本会失败。可用 `GSTS_SIM_IMPORT_FIXTURE` 指向同形花间茶会原包加验。
- `npm run build:clean` 强制全量编译。普通 `npm run build` 支持增量。两者都先在 dist.tmp 完成编译、复制资源并检查入口。目录持续被占用时停止发布。中断留下 .gsts-build.lock 时先核对文件内 PID 和实际进程。若有 dist.previous，先保留两份、检查入口和缓存，恢复最后一次成功的产物后再全量构建。
- `npm test` 经 pretest 调用宿主回归，并清理测试生成目录。只在隔离工作树运行，保持 --noinject。缺少本机测试图时，在独立临时目录下按测试配置布置 tests/fixtures/signals/register-target.gil 副本，将 GSTS_BEYOND_LOCAL_ROOT 仅对测试进程指向临时目录。
- 音频信号用例需含 qax_ping、qax_pong、qax_bgm 的离线注册表副本。将样本复制为 `qax-offline/1/Beyond_Local_Save_Level/1073741852.gil`，设置 GSTS_BEYOND_LOCAL_ROOT 指向这个 qax-offline，运行 `node bin/gsts.mjs -c tests/qax_bgm/gsts.config.ts --noinject`。这只验证生成结构。
- 方块大战在项目目录执行 `node qxqy/run-l0.mjs` 和 `node tools/reuse-audit.mjs --check`。真机操作另走项目的写回与验证流程。

## 资产归档

保留原始资产。先记录所有工作树的提交、索引、未暂存和未跟踪文件。Git bundle 只能还原提交，另存本地文件与 SHA-256 清单，验证归档可读、哈希一致。嵌套仓库、大小写别名和原本忽略的资料单独核对。临近移动前重验内容和文件状态，变化时停止。

分开处理三类文件。把独有脚本和最小回归样本提炼进版本库。发布素材、完整地图快照和故障证据进入仓库外按项目与时间组织的受控归档，保留原相对路径和索引。可重复生成的结果只对确切路径增加忽略规则。需要保留原路径的本地资料可以使用当前工作树独有的精确路径清单，保留用户原有排除规则。不要整体忽略 .scratch 或所有截图、脚本、文档。

移动实验目录后再次枚举未跟踪项。原目录中的 .gitignore 一旦移走，原先不可见的内容可能出现。对新增清单重新执行备份和验证，再处理。恢复时把归档先解到独立目录，核对当前版本与原哈希后按需取回。
