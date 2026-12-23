---
name: game-sfx-kit
description: 千星游戏开发时试听、选择和接入背景音乐与音效。用户说打开音乐台、挑配乐、试听 BGM、换歌、调歌单、比较曲目或“选好了”，启动本机 BeydMusic 试听页或读取已提交方案。用户说音效挑选器、SFX、PlayAudio2D、拖尾、音效断言时，走音效页和 Lua 接入验证。
---

# game-sfx-kit · 千星配乐与音效

## 动手前

- 背景音乐和音效各有编号库。同一个数字可能指两条完全不同的声音。
- 试听时直接打开工具，给用户可点的地址。优先复用服务，保留用户已打开的页面和选择。
- 换项目或比较不同版本时新建或复制方案，避免改到别的游戏。
- 先读用户提交的版本、时间和顺序。只试听、收藏或保存草稿时保留现有游戏配置。
- 浏览器播放、模拟器调用记录、真机听感分层报告。网页无法证明正式服播给了正确的玩家。
- 下面命令从 `workspace/tetris` 执行，服务只监听本机。

## 1. 打开音乐试听、选歌、调顺序

1. 先读 `http://127.0.0.1:8101/health`，检查 `app=beyd-picker` 和 `available/total`。首次运行或需要打开页面时执行 `node tools/music-select.mjs --open`。它会启动或复用服务并打开默认浏览器。把 [千星音乐台](http://127.0.0.1:8101) 发给用户，保持服务运行。
2. 左侧选方案，点歌名选替换位置。右侧点曲名直接听，点「用这个」替换。需要连续加歌时选「追加到末尾」。星标收集候选，「听中段」配「快听 12 秒」连续比较。按 / 搜索，回车听首条，↑ ↓ 切歌，空格暂停，F 收藏。左侧「顺序试听」只听当前歌单。
3. 告知用户选好点「提交选择给 AI」。用户说已提交时运行 `node tools/music-select.mjs --choice`，核对 `profile/name/at` 和 `tracks` 的有序 `id/title/ms`。它读取 `tools/music/local/choice.json`。草稿 `profiles.json` 与提交分开，切换方案后仍以指定提交为准。页面提供 Lua、JSON、文本导出，提交只写本机。
4. 接入方块大战时，按提交顺序更新 `lua/tetris/music_catalog.lua` 和整秒换算的毫秒字段。保留 `core_music.lua` 原存档槽号，新曲追加，核对角色主题仍在歌单。按 `server-v14/tools/guide-archive/README.md` 同步构建 B 的曲号、时长和起播表。跑 `node qxqy/run-l0.mjs`、`node qxqy/music-ir.test.mjs 候选目录/run.json`、`node qxqy/music-play.mjs .scratch/新目录` 核对异席、重进和切歌。写回授权与读图按项目规则。其他游戏核对自身接口。

**取曲排查**　默认从 Windows 启动器登记路径只读 BeydMusic 包。缺曲时检查 `/health` 的 issues，前台运行 `node tools/music-select.mjs --game "游戏目录或 BeyondUGC" --port 8111` 查看读数。该端口的页面地址同步改为 8111。缺少 game-forge 仅影响附加关键词。2026-12-23 实测 8 包 207 首，188 首有附加关键词。编号表、复测与更新见[工程复用入口](../../../workspace/tetris/docs/REUSE.md#自选背景音乐)。

## 2. 打开音效试听、接入、核验

- 要试听音效就走 [sfx-web](references/sfx-web.md)。从本工程执行 `node ../../scripts/py.mjs sfx-web/serve.py`，打开 [音效挑选器](http://127.0.0.1:8100)。读 `sfx-web/choice.json` 的 `profiles[方案编号].slots`，顶层 slots 仅兼容旧版。
- 选音色、类目和时长看 [音效选型 §2–3](references/sfx-integration.md)。离线查询用 `node ../../.agents/skills/game-sfx-kit/scripts/pick.mjs --cat 6 --max-dur 0.18`。
- 接 Lua、查 `game.PlayAudio2D`、帧闸、环境音停止、模拟器断言和真机差异看同一参考 §4–9。保留 [SFX 模板](assets/sfx-template.lua) 的异常保护和帧闸。音效库约束只用于音效。
