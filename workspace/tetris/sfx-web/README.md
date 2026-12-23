# sfx-web · 音效挑选器（多 profile）

浏览器里试听官方 1997 条音效 → 填进某个 profile 的槽位 → 导出 Lua 表/JSON → `POST /save` 落盘给 AI 读。

**用法与接口文档**（权威，含 profile schema、三种 POST body、预算标注）：
`.agents/skills/game-sfx-kit/references/sfx-web.md`
（技能 `game-sfx-kit`；选型判据见该技能 `SKILL.md` §3）

从 `workspace/tetris` 运行，已有服务时直接打开[元素反应](http://127.0.0.1:8100/?profile=tetris-reactions)。16 种反应按语义分槽，前五条按音色名称和时长推荐。扩散和结晶各自共用一种音色。同图标的碎冰、激化和绽放各分支独立选择。读取 `choice.json` 的 `profiles["tetris-reactions"].slots`，自动保存也会更新该文件。

```powershell
node ../../scripts/py.mjs sfx-web/serve.py
node ../../scripts/py.mjs sfx-web/check.py
```

音效页使用 **8100**，8099 留给项目记忆服务。`check.py` 在独立副本和临时端口运行 29 项浏览器断言，避免写入用户方案。可通过 `SFX_CHROME` 指定浏览器程序。

文件：
- `index.html` — 页面（profile 下拉 / 槽位 / 目录 / 导出）
- `catalog.json` — 1997 条 `{id,name,cat,catId,dur,named}`，由 `game-sfx-kit/scripts/build-catalog.mjs` 生成
- `profiles.json` — 权威状态（`GET /state` 同构）
- `choice.json` — 每次保存同时写入；v2 + legacy 顶层（`slots`/`selected` 固定取 tetris profile）
- `serve.py` — 静态服务 + `GET /state` + `POST /save`
- `e2e.mjs` — 无头浏览器端到端验证（headless Chromium + CDP，零第三方依赖）

重新生成 catalog：

```bash
node .agents/skills/game-sfx-kit/scripts/build-catalog.mjs \
  --data /tmp/audio-data.json \
  --library .agents/skills/game-sfx-kit/assets/sfx-library-full-20261027.md \
  --all --out workspace/tetris/sfx-web/catalog.json
```
