# 全局技能恢复记录（2026-12-10）

> 背景：Win11 上 `scripts/skills-health.py` 长期报 6 个死引用——路由表引用的全局技能在本机不存在
> （`~/.agents/skills` 目录当年未从 Arch 迁移）。用户令「在桌面的 Arch 家目录里找一下，应该可以恢复的」。

## 来源

桌面 `Arch 家目录.lnk` → `H:\@home\h`（Arch home 挂载点）。技能实体在
`H:\@home\h\.agents\skills\`（portable-knowledge 仓库，git 管理）。

## 恢复结果（用户级目录 `C:\Users\Administrator\.agents\skills\`，不在本仓库 git 里）

| 技能 | 恢复方式 | 备注 |
|---|---|---|
| bilibili-learn | 原样复制（8 文件） | — |
| isolated-model-evaluator | 原样复制（10 文件） | 依赖 `pi` CLI，Win11 需另装 |
| oneshot-prompt-builder | 原样复制（12 文件） | — |
| pkc-project-operator | 原样复制（8 文件） | PKC 运行时在 Win11 仍未就绪 |
| task-command-center | 原样复制（1 文件） | — |
| qxqy-simulator | 从 `H:\@home\h\miliastra-beyond-simulator\skill\SKILL.md` 恢复并补 frontmatter | 它是 `dsh-plugin-beyond-simulator` 动态提供的技能副本；**装了该插件后应删除本副本**，否则同名可能漂移 |

另：根 `AGENTS.md`「依赖与网络」里把 pip 包名 `imageio-ffmpeg` 写成了反引号标识符，被体检脚本误当技能引用；
已改成普通文本（它不是技能）。

## 验证

`node scripts/py.mjs scripts/skills-health.py` → **PASS（37 技能引用全部可解析，0 悬空链接，0 同名双实体）**；
新会话技能目录已能看到这 6 个技能（本会话实测：catalog 已列出）。

## 后续注意

- 这批技能在**用户级目录**，不随仓库 clone；换机时需重做本恢复（或改走 portable-knowledge 仓库安装）。
- 若后续安装 `dsh-plugin-beyond-simulator`，先删 `~/.agents/skills/qxqy-simulator` 再让插件接管。
