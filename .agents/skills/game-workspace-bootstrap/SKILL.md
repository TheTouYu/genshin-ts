---
name: game-workspace-bootstrap
description: 新建千星沙箱（Genshin-TS）游戏工程时，用「目录链接」把主仓库技能套件挂到新工程，并生成 AGENTS/README/.gitignore/锁文件的一键流程；以及链接断了、主仓库搬家、技能迭代后的自检与修复。当用户说「新建游戏工程/开新项目/把技能配好/别复制技能/链接技能/检查技能链接」，或 `game-from-scratch` 阶段 0 需要立工程时使用。
---

# 游戏工程引导（技能挂链接，不复制）

## 一条命令

收到一句玩法时先按 [制作与验收](../../../frameworks/qxqy-ui/templates/README.md) 选路。匹配的原型直接用 `node scripts/create-game.mjs "原句"`，已含建工程、自测、原生构建、网页与本机房间。定制开发可用下方普通入口。2D 模板加 `--template 2d-ui`，玩法在 `lua/game/`，工具链调用宿主路径，技能通过链接共享。

```bash
# 在 genshin-ts 主仓库根目录
node scripts/bootstrap-game.mjs --name my-game                 # 默认 2d 套件，建在主仓库同级目录
node scripts/bootstrap-game.mjs --name my-game --with-tools    # 连 tools/ 一起挂（真机脚本要用）
node scripts/bootstrap-game.mjs --name my-game --title "游戏正式名" --with-toolchain # 拆仓复用编译器
node scripts/bootstrap-game.mjs --name my-game --profile min   # 只要 6 个最小技能
node scripts/bootstrap-game.mjs --name my-game --profile 2d-review --template 2d-ui # 15 个制作技能加 4 个工程与复盘技能
```

产出：工程目录（`src/ docs/ tests/`；`--with-toolchain` 时玩法用 `game/`，`src/` 是共享链接）+ `docs/CURRENT.md` 短入口 + `AGENTS.md` + `README.md` + `.gitignore`
+ `.agents/skills.lock.json` + `.agents/skills/*`（**junction / symlink**）+ `git init -b main`。

## 为什么必须用链接

- 技能只在主仓库维护一份，**改完立刻对所有工程生效**，不会出现「三份副本哪个是新的」。
- 复制会让同一技能出现两份实体，违反「同名技能只准一份」的红线；副本还会随迭代漂移、无人回收。
- 锁文件只记录 `mainRepo / mainHead / profile / skills`，用来**检测漂移和复现**，不是副本。

## 自检与修复

```bash
node scripts/bootstrap-game.mjs --check  --dir <工程>   # 退出码 1 = 有问题
node scripts/bootstrap-game.mjs --relink --dir <工程>   # 断链/搬家/目标不符后重建
```

`--check` 的六类判据：不是链接（被复制/被删）、链接目标不符、目标里没有 `SKILL.md`、
多出未登记条目、主仓库 HEAD 漂移（技能内容已更新，要复现就 checkout 到锁的 commit）、主仓库搬家。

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

## 规则

1. **目标不能放在主仓库内部**（会递归）；脚本会拒。
2. 模板默认跳过已有文件。`--force` 还可覆盖模板同名文件，勿用来刷新已编辑的工程。
3. 工程保留源码、文档和 `.agents/skills.lock.json`。链接目录 `.agents/skills/` 已在 `.gitignore` 里。
4. 要改技能 → 改主仓库并提交 → 各工程 `--check` 会报 HEAD 漂移（预期），链接本身已生效。
5. 新增技能要进套件 → 改脚本 `PROFILES` + 重跑 bootstrap（已有工程用 `--relink` 也可，但新技能列表以脚本为准）。
6. 修链接先只读核对 `--check`。涉及删除先核授权与真实目标，勿递归清理。
7. 不要用 `cp -r` 验证「复制会怎样」——会顺着链接递归自我复制（实测路径爆炸）。

## 故障速查

| 症状 | 处理 |
|---|---|
| `--check` 报「不是链接」 | 被复制或删了 → `--relink` |
| 报「链接目标不符」 | 主仓库目录移动过 → `--relink` |
| 报「主仓库 HEAD 变了」 | 期望行为（技能已更新）；要复现旧行为就 checkout 到锁的 commit |
| 技能名不存在 | 主仓库 `.agents/skills/<name>` 没有 `SKILL.md`，先建技能 |
| 游戏工程里技能改了没生效 | 检查是不是被复制成实体目录；`lstat` 应是符号链接 |

## 与其它技能的衔接

- 工程立好先读 `docs/CURRENT.md`：全新游戏进入 `game-from-scratch` 阶段0；已有游戏按当前任务加载，不自动重建地图。重复执行保留既有AGENTS/README/CURRENT；游戏专用预检不复制到任意新游戏。
- 技能体积与合并式落盘 → `skill-creator` + `scripts/skills-budget.mjs`。
- 同名技能副本审计 → `agents-md-auditor`。
