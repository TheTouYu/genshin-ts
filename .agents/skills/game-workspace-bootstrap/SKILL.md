---
name: game-workspace-bootstrap
description: 在 Codex 或 DSH 的空文件夹新建千星游戏、初始化游戏项目、继承游戏核心能力或挂载技能时使用。也用于游戏项目自检、资产检索、回灌与断链修复。支持 2D UI 和 3D 原生节点图，自动连接私有记忆与共享经验。
---

# 在当前目录初始化千星游戏

用户要开游戏、在空目录给出一句玩法或要求初始化时，保留当前工作目录。先看当前目录和隐藏文件。宿主外的独立空目录直接运行以下一条 PowerShell 命令。默认 2D，原生物理、造物和 3D 游戏在末尾加 `--3d`。可选 `--title "游戏名"`，默认取目录名。使用 Codex 或 DSH 的任一入口，二者共用同一实现。

```powershell
node "$HOME/.codex/skills/game-workspace-bootstrap/scripts/start.mjs" init
# DSH 入口等价
node "$HOME/.dsh/skills/game-workspace-bootstrap/scripts/start.mjs" init
```

自定义用户目录时用本技能所在目录的 `scripts/start.mjs` 绝对路径。已初始化则原地复检。已有内容先读自身 AGENTS 和 CURRENT，不另起目录。若宿主内发起新建，按用户指定的独立目标运行。共享安装由宿主 `node frameworks/game-studio/install.mjs` 管理。

1. 读生成的 AGENTS、docs/CURRENT.md 和 docs/STUDIO.md。核对两桶、链接、样例测试与空地图。`node game.mjs doctor "本作关键玩法"` 实查共享经验。搜索未命中时用共享桶及案例桶主动补证。读取历史只取证，沿用当前授权。
2. 收到玩法继续完成。先 `node game.mjs find "功能词"` 查源码、证据及测试。`node game.mjs history opening codex` 或 `node game.mjs history physics dsh` 可查用户原话。2D 的 kit/reuse 有音乐、音效、存档、动态层和解锁源码。3D 按需 take。另建本作身份和绑定。
3. 当前会话若未刷新技能列表，直接读取工程 `.agents/skills/game-from-scratch/SKILL.md`，按其实际链接目标解析引用。先做原创、能试玩的一次选择。海港、森林仅供工程测试。每轮按 docs/STUDIO.md 完成项目日记、最小反例和分享；跨项目证实的共性经验用 memo_write 的 folder 指向 .agents/studio.json 的 core，私有细节留在本桶。

## 多人、元素与引导

遇到这些需求先 `node game.mjs find battle`。新 2D 已含八项，旧工作室工程或 3D 可 `node game.mjs take battle`。读结果中 example 的同名函数，按需要接线并改成当前游戏的规则。

- 多人先用 coop 明确每人的操作权和伙伴，再用 signal、sync 划分输入、队内提示、观战、补帧与结算。复测越权、错轮、丢包和重放。
- 元素先 `node game.mjs icons` 查编号和变体，再按 reaction 的结算事件驱动反馈和图鉴。
- opening 用真实动作教会第一手，discovery 首次遇到才教，charge 是历史浮层。撤掉提示再验能否独立完成。`node game.mjs doctor` 验本地模块，`node game.mjs test battle` 验原作离线回归。另验本作服务端和设备。

## 旧工程维护

下面命令从宿主运行，目标用实际工程绝对路径。脚手架默认 15 项，2d-review 为 19 项，studio 为 31 项。链接指向同一份源，修改后其他工程立即可见。锁文件用于对照版本。宿主 HEAD 变化先对照差异，保留当前分支。

## 自检与修复

```bash
node scripts/bootstrap-game.mjs --check  --dir <工程>   # 退出码 1 = 有问题
node scripts/bootstrap-game.mjs --relink --dir <工程>   # 断链/搬家/目标不符后重建
```

`--check` 的六类判据：不是链接（被复制/被删）、链接目标不符、目标里没有 `SKILL.md`、
多出未登记条目、主仓库 HEAD 漂移（与锁定快照比较）、主仓库搬家。

## 地图所有权（硬规则，2026-12-01 事故）

本地试玩允许地图字段为空。需要写地图时，先核授权，工程必须有自己的地图。

```bash
node ./bin/gsts.mjs maps:create --name "<工程名>"          # 记下返回的 map id
node scripts/bootstrap-game.mjs --set-map <id> --dir <工程> # 登记到 .agents/project.json
node scripts/assert-map-owner.mjs --map-id <id> --dir <工程> # 每次写地图前跑，exit 1 = 不许写
```

- 允许对别人的地图做的事**只有** `list / inspect / read / explain`（只读）；要复用素材先复制成自己的地图再写。
- 禁止写别人的：关卡变量、信号（含 `signals update`）、成就、挂载、脚本注册、GIA 注入。
- 事故实证：独立重建模型把服务端图注入到方块大战的生产地图 `1073741834`，还 `assets:signals update`
  改了 `tetris_settle` 的参数——用户的游戏被别的项目改坏。

## 原件保护

先 --check，再对照故障目标。--relink 只重挂原锁列表。需要替换损坏链接时先核实际路径和删除许可。默认重跑保留既有模板；--force 会覆盖，需单独确认。联动改变共享技能前读 skill-creator 和技能体积检查规则。
