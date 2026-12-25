# 从方块大战拿什么，如何验证

> doc-type: H
> status: historical
> updated: 2026-12-25
> [系统复盘](README.md) · [现役复用导航](../REUSE.md) · [异题制作](../../../../frameworks/qxqy-ui/templates/README.md)

## 一次只解决一个反馈

下表在项目目录使用。先 `node tools/iteration.mjs --list`，再 `node tools/iteration.mjs <主题>` 查看文件、用例和边界。追加 `--l0` 只跑对应逻辑，或 `--run --jobs=2` 加回放。可以叠加主题，自动去重。47 个逻辑用例是常见反馈的快捷入口，其余依然属于正式 L0。37 组直接开局回放按主归属各出现一次。

| 主题 | 先看问题 | 直接开局回放 | 易漏的一侧 |
|---|---|---|---|
| first | 新用户知道目标吗 | solo、lessons、goals | 已解锁的老存档会绕过教学 |
| input | 能否动、停、切回 | keys、switch | 手机按下与松开，后台键穿透 |
| space | 聊天与宽屏 | chat | 官方聊天本体只在设备核 |
| art | 角色、壁纸与成长 | demo、folio、rewards | 装备与购买、同头像、重进 |
| audio | 个人选曲与战斗反馈 | audio | 草稿与定稿、连续响、静音 |
| room | 房间、单机与观战 | lone、crowd、six、return | 入房后不一定上场 |
| pair | 两人如何配合 | multi、together | 另一个输入者和镜像端 |
| burst | 时停和接管 | burst | 首移、返还控制权、旁观者 |
| reactions | 主动反应与余留物 | grow、quicken、hyper、burgeon、volts、combo | 同帧、换序、带到下一块 |
| health | 生命、护盾与受赠 | gift、ice、mixed、active、waiting、fresh、shield | 反冻归属、盾与残影 |
| rules | 规则与图鉴 | handbook、elements | 已发现与未发现的说明 |
| solo | 单人连续局 | rounds、pause | 暂停不应停止整个房间 |
| end | 终止、胜负、发奖 | finish、last、settle | 积分更高也可能先输，早退另查真图 |

**例**　“联机时扣血看不清”，先 `node tools/iteration.mjs health pair`。固定同一盘的受伤、吸盾和回复，再看两个客户端的实血与拖尾有无重复触发。若要解释设备上卡顿，另取匹配 f23 的局内采样。跨端模拟没有 GPU 和实际传输的结论。

## 盘点口径

冻结提交 `bfd0b55c`。按项目路径追到 2026-10-23，587 笔相关提交，10、11、12 月分别 207、106、274。一次提交可包含多个主题。按 Git 树逐项盘 2,327 个文件，见[各目录清单摘要](measurements.json)。这是冻结基线的路径和内容标识，未把后续新文件、忽略项或实际存档混入。文档多含历史图片，不代表 1,639 条现行规范。

| 基线范围 | 文件 | 可复用内容与入口 | 成本和边界 |
|---|---:|---|---|
| lua | 102 | [棋盘与对战](../../lua/tetris/core_arena.lua)、[元素](../../lua/tetris/core_element.lua)、[整屏](../../lua/tetris/view_quick.lua)、[反馈](../../lua/tetris/view_element_fx.lua) | 引擎只进 platform，视图产描述。主入口本轮测 169/200 局部量，新增规则进 core 层 |
| server-v14 | 28 | [房间服务端](../../server-v14/README.md)、[模型](../../server-v14/tools/room-model.test.mjs)、[实图核对](../../server-v14/tools/verify-graph.mjs) | 复用状态与反例。图 ID、变量和挂载跟工程走。不得复制真实地图写回参数 |
| qxqy | 70 | [回放](../../qxqy/v14-entry.mjs)、[矩阵](../../qxqy/quick-matrix.mjs)、[出图](../../qxqy/shot-style.mjs) | 有模拟器依赖。默认用新目录，不写真实游戏 |
| tests-lua | 129 | [全量入口](../../qxqy/run-l0.mjs)、[随机共操](../../tests-lua/arena_fuzz_test.lua)、[实际视图](../../tests-lua/arena_feedback_test.lua) | 121 个本轮发现的测试，文件数不等于套件数 |
| tests | 98 | 历史与专项输入、回放资料 | 改规则先查[复用索引](../REUSE.md)，不拿旧场景通过数代替现役 |
| tools | 66 | [日志](../../tools/room_log.py)、[负载](../../tools/room_perf.py)、[策略对照](../../tools/element-playtest.lua)、[拟合](../../tools/fit-primitives.rs) | 按输入工具选用。原始日志与用户资料不打包 |
| docs | 1,639 | 首选[交接](../HANDOFF-multiplayer-20261205.md)、[规则](../multiplayer-rules-v1.md)、[架构](../ARCH.md) | 根层 76 个 Markdown，其中 15 份复盘另见[去向](coverage.md)。旧截图禁当基准 |
| art | 58 | [宣传制作记录](../../art/release-3.0/README.md) | 复用镜头节奏和说明方法。素材使用看权属与指定来源 |
| sfx-web | 8 | [试听工程](../../sfx-web/) | 复用试听与定稿分离的流程，避免带出个人选择与音乐 |
| device-package | 53 | 历史构建输出 | 未作为下一款模板或部署输入 |
| .scratch | 74 | **仅计已受管项**。本机实验另扫 | 不按目录复制，不改原件 |
| 项目根 | 2 | [工作约定](../../AGENTS.md)及根部文件 | 当前工作树和分支每次实际读取 |

## 元资产套件

| 想复用 | 先拿这个 | 怎么接，怎样知道没跑偏 |
|---|---|---|
| 新游戏立项 | [game-from-scratch](../../../../.agents/skills/game-from-scratch/SKILL.md)和[一句话任务](../../../../frameworks/qxqy-ui/templates/one-line.md) | 把用户原句留在工程。动词超出现成规则就走定制路线，先交付一个有后果的选择 |
| 工程初始化 | [bootstrap](../../../../scripts/bootstrap-game.mjs)、[创建器](../../../../scripts/create-game.mjs)、[工作区技能](../../../../.agents/skills/game-workspace-bootstrap/SKILL.md) | 新建宿主外目录。2d-review 是常用 15 项加复盘相关 4 项。链接让本机共用同一源，换机器核主仓库位置并检查锁 |
| 引擎隔离与绘制 | [框架技能](../../../../.agents/skills/qxqy-ui-framework/SKILL.md)、[共享比对](../../../../frameworks/qxqy-ui/tooling/check-shared.mjs) | platform、view_layers、view_node、render、scenes、app、view_kit 共 7 件。小工程按需带入 3 件。比对发现分叉先看改动方向，别双向覆盖 |
| 场景与动效 | [两幅原创底图](../../../../frameworks/qxqy-ui/art/README.md)、[视图](../../../../frameworks/qxqy-ui/templates/2d-ui/lua/game/view.lua)、[操作时钟](../../../../frameworks/qxqy-ui/templates/2d-ui/lua/game/app.lua) | 画面先留棋盘、标题和操作区。原图经同一工具拟合，成品使用背景 2,441 个控件。测最大前景、静态实例、布局与消退 |
| 玩法与关卡 | [规则](../../../../frameworks/qxqy-ui/templates/2d-ui/lua/game/rules.lua)、[关卡负例](../../../../frameworks/qxqy-ui/templates/2d-ui/tests/decisions.lua) | 从题材、关卡和输入复盘。保留解法上界、撤销和失败。另做等成本对照。换动作时重写对应反例 |
| 多人 | [房间逻辑](../../../../frameworks/qxqy-ui/templates/2d-ui/lua/game/room.lua)和[协议用例](../../../../frameworks/qxqy-ui/templates/2d-ui/tests/room.mjs) | 轮换、投票、建议、观战、回应机会、人数不足、迁主、重开。只复用适配目标平台的部分。现役方块多人是另一套实时协议 |
| 验收和复盘 | [整体验收](../../../../frameworks/qxqy-ui/tooling/check-game.mjs)、[结果复核](../../../../frameworks/qxqy-ui/tooling/review-game.mjs)、[复盘技能](../../../../.agents/skills/task-retrospective/SKILL.md) | 测完从最新结果反查输入、交付物和图片。转移经验至少换一次规则与画风，人工意见另记在[试玩卡](../../../../frameworks/qxqy-ui/templates/2d-ui/docs/PLAYTEST.md) |

**不外带**　角色专属内容、玩家资料、音乐、商业标识、地图与真实资源 ID、外置脚本目录、真实存档及临时材料，均不自动进入新游戏。两套新作只用了新绘场景、程序图形、短音效与可复用代码。

## 重建工坊与复查下载件

已收到离线包时，解压后打开 `index.html` 即可。资料、现场画面和游戏已在包里。编辑器、模拟器、开发技能不随包复制。动作回放是两盘试验的八个确定读数，完整数据和命令在包内 `review/decisions.json`。记录只收录主动开启的单人盘面，离开关卡或手动停止即收尾。缺步拒绝导出，首步时间包含等待。复测操作和原句会跟着包走，分享前请检查。

从仓库重做用[工坊入口](../../tools/review-showcase.mjs)。需要可用的 Lua 5.3、Node、Git、浏览器、模拟器以及[原依赖](../../../../frameworks/qxqy-ui/templates/README.md)。下面命令从本项目目录开始。`$dest` 所在父目录需可写，目标为宿主仓库外的新目录。在此期间保持源码与提交不变。

```powershell
$dest = Join-Path ([IO.Path]::GetTempPath()) ('studio-' + [guid]::NewGuid().ToString('N'))
node tools/review-showcase.mjs --rebuild $dest
node tools/review-page/verify.mjs "$dest/index.html" "$dest/check"
Push-Location ../..
node scripts/py.mjs workspace/tetris/tools/review-page/verify-exports.py "$dest/check" "$dest/game-studio-3.0.zip"
Pop-Location
```

1. [空目录重建](../../tools/review-page/rebuild.mjs)从两条原句建 `tide`、`grove`，各跑完整生成。另跑 `node qxqy/shot-style.mjs all cur --fresh --out=<目录>/style` 和 `gift together six` 三组。单独的教学局不依赖此命令。原正式盘指纹或网页内容变化会中止这份历史复盘的组装，变更项目应另作记录。
2. [画面核对](../../tools/review-page/reference.mjs)区分初批构图和带摘要的回放，保留画布、版本和接收者。重建图标明“重建采集”，历史统计仍指本轮的 `batches.json`。一次仓库外重建两款三件运行文件与原件分别一致，三组 22 张图的分组摘要也一致。三组不能外推完整回归。
3. [浏览器验收](../../tools/review-page/verify.mjs)实按工坊、[定制任务书](../../tools/review-page/brief.mjs)、第五句、两个记录包、八个动作、两套七项对照、全图与正文。不同宽度及操作共留 16 张图。[包核对](../../tools/review-page/verify-exports.py)读取真实下载，核 CRC、任务书与原句、运行文件、29 张原帧与记录所属项目。当前[离线包](../../tools/review-page/bundle.mjs)只封入工坊、说明、摘要、12 份资料和两份 29 件工程。定制任务与评语样本只在验收目录。
4. 要独立复跑，解压 `check/observation-*-L1.zip` 或 `L3.zip` 到不同空目录，在每个目录运行 `lua53 tests/observed.lua` 和 `lua53 tests/play.lua`。第五句普通包另作完整 `check-game.mjs`，比对网页、房间程序和启动脚本。只对自己生成和检查过的代码运行这些命令。

保留原件时也可用 `node tools/review-showcase.mjs <海港工程> <森林工程> <新网页> <新资料包> --reference <原始采集目录> --bundle <新离线包>`。默认只接收当次两个编号、八张现场图和原回放摘要。用重建后同一版本的新采集重排页面时，明确加 `--rebuilt`，不能把新批次标成原批。

## 复算与维护

以下从 `workspace/tetris` 执行。需要本机 Node 24、Lua 5.3 和 Git 对应历史。图形回放依赖已配置的千星模拟器。中间结果另取新目录。

```powershell
node tools/review-30.mjs --inventory --check
node tools/review-30.mjs --check
lua53 tools/tide-p0/checks.lua --sweep
lua53 tools/tide-p0/school/checks.lua
lua53 tools/tide-p0/school/strike-check.lua
lua53 tools/tide-p0/counterplay.lua --scan
lua53 tools/tide-p0/causes.lua
lua53 tools/tide-p0/counterplay.lua --choices
node --test tools/review-30.test.mjs tools/review-batches.test.mjs tools/iteration.test.mjs
node tools/iteration.mjs --check
node tools/reuse-audit.mjs --check
```

首条比对 Git 历史和已冻结的会话聚合，不读取个人会话。第二条再跑规则试验、10 关、5 种武器和两手等时反例。会话原件的复算命令单列在[来源表](sources.md)。旧样本变化时先判断来源，再用 `--out 新文件` 比较，不覆盖原始材料。

本地仍保留原件时可比[本轮凭据](batches.json)。首批 L0 日志、原始矩阵和 8 张独立出图在 `.scratch/sysretro-1225-ab81`，同目录 `sealed` 为后续带摘要的 37 组。局部批在 `.scratch/iteration-1798177685651-24780`。这些是定位线索，换机不可假定存在。初批 37 组无运行时图片摘要，只能确认现存样本结构。重复检查工具已更新也会拒签旧生成批次。

```powershell
$sample = '.scratch/sysretro-1225-ab81'
node tools/iteration.mjs --archive --audit "$sample/sealed"
node tools/review-batches.mjs $sample .scratch/iteration-1798177685651-24780 <海港工程> <森林工程> "$sample/route-3ed531f9-r2" "$sample/flip-2ef0e9d5-r2" --check
```

重建自己的本地证据用 `node qxqy/run-l0.mjs`、`node qxqy/quick-matrix.mjs --list` 后按[工作约定](../../AGENTS.md)完整跑适用层级。复盘目录不提交玩家日志、绝对路径清单或截图全集。新增正式链接先精确暂存再运行复用核对。

[十关模拟器实按](../../tools/tide-p0/school/route.mjs)本轮跑通十关、29 张图，独立进度到挑战。需要本机已有的 `.scratch/mega-cook-1224/play/assets/`，本机盘点 153 件、63,672,804 字节，不能宣称随仓库可重建。可移植的是[十条输入](../../tools/tide-p0/school/routes.txt)及其等时逻辑检查。共享体力、命中和挥空另用独立的武器检查。

从宿主根复核框架、技能和新增账本。账本不指定范围会涉及其他游戏、设备和环境。最后三行分别跑 6 个新增条目的正反例、4 个旧工具的隔离反例、全仓命令登记静态审计。完整项目与快速模式的区别看[生成手册](../../../../frameworks/qxqy-ui/templates/README.md)。

```powershell
lua53 frameworks/qxqy-ui/tests/run_all.lua
node frameworks/qxqy-ui/tooling/check-shared.mjs
node scripts/py.mjs scripts/skills-health.py
node .agents/skills/agents-md-auditor/scripts/audit.mjs
node scripts/py.mjs tools/failure-ledger check --ids F-20261225-102 F-20261225-103 F-20261225-104 F-20261225-105 F-20261225-106 F-20261225-107
node scripts/py.mjs scripts/tests/instrument-failures.py
node scripts/py.mjs tools/failure-ledger check --audit-inject
```
