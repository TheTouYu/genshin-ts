---
name: game-workspace-bootstrap
description: 新建千星沙箱（Genshin-TS）游戏工程时，用「目录链接」把主仓库技能套件挂到新工程，并生成 AGENTS/README/.gitignore/锁文件的一键流程；以及链接断了、主仓库搬家、技能迭代后的自检与修复。当用户说「新建游戏工程/开新项目/把技能配好/别复制技能/链接技能/检查技能链接」，或 `game-from-scratch` 阶段 0 需要立工程时使用。
---

# 游戏工程引导（技能挂链接，不复制）

## 一条命令

```bash
# 在 genshin-ts 主仓库根目录
node scripts/bootstrap-game.mjs --name my-game                 # 默认 2d 套件，建在主仓库同级目录
node scripts/bootstrap-game.mjs --name my-game --with-tools    # 连 tools/ 一起挂（真机脚本要用）
node scripts/bootstrap-game.mjs --name my-game --profile min   # 只要 6 个最小技能
```

产出：工程目录（`src/ docs/ tests/`）+ `AGENTS.md` + `README.md` + `.gitignore`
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

## 规则

1. **目标不能放在主仓库内部**（会递归）；脚本会拒。
2. **已有真实目录不覆盖**：`--force` 只重链「指向不对的链接」，不删真实目录。
3. 工程 git **只提交** `.agents/skills.lock.json`；`.agents/skills/` 已在 `.gitignore` 里。
4. 要改技能 → 改主仓库并提交 → 各工程 `--check` 会报 HEAD 漂移（预期），链接本身已生效。
5. 新增技能要进套件 → 改脚本 `PROFILES` + 重跑 bootstrap（已有工程用 `--relink` 也可，但新技能列表以脚本为准）。
6. Windows 删链接用 `cmd /c rmdir <path>`（`Remove-Item` 在非交互会话会失败）；POSIX 用 `rm`。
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

- 工程立好后，进入 `game-from-scratch` 阶段 0，它会按「能力面 × 技能加载表」逐阶段加载。
- 技能体积与合并式落盘 → `skill-creator` + `scripts/skills-budget.mjs`。
- 同名技能副本审计 → `agents-md-auditor`。
