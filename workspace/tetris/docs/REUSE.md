# 方块大战｜复用入口与实验收尾

> 状态：项目维护入口；下表是已复跑的工具，不是要求提交全部实验的清单。
> 来源：受管代码、默认回归、模拟器回放及冻结样本；现场版本与原件位置见[交接首节](HANDOFF-multiplayer-20261205.md)。
> 最近校验：2026-12-25
> 适用范围：`workspace/tetris`，v14 单房单场。除注明外，命令在本项目目录执行。均不部署。

## 收到反馈后先缩小复测范围

跨项目复用从[房间信号](room-wire-v14.md)、[元素规则](element-reactions-v1.md)和[开局教学](quick-play.md)开始。宿主 `frameworks/game-studio/README.md` 和同目录 `battle.lua` 提供八项离线用例。在已初始化的独立工作室项目运行 `node game.mjs find battle` 查共操、信号、元素图标和引导，`node game.mjs icons` 查图标变体，`node game.mjs test battle` 跑本工程关联 L0。服务端图与地图只作来源核对。

五款游戏[逐帧复盘、试验边界与复跑方式](review-3.0/film-study.md)。[从录屏按时间戳取帧](../tools/film-study/measure.py)和[生成本地观察页](../tools/film-study/build.mjs)。[六关加每日题](../tools/tide-p0/school/try-garden.cmd)和[直接试今日花圃](../tools/tide-p0/school/try-today.cmd)属于独立模拟。先用[布局验算](../tools/tide-p0/school/layout-check.lua)或[候选与反例](../tools/tide-p0/school/garden-check.lua)查选择，再跑[首局与录片](../tools/tide-p0/school/study-run.mjs)、[连续关卡](../tools/tide-p0/school/garden-run.mjs)、[本机集章](../tools/tide-p0/school/daily-test.mjs)的相关项。

3.0 的[系统复盘](review-3.0/README.md)列出已推翻的判断、下一轮验证和异题试玩结果。找可用模块看[资产清单](review-3.0/assets.md)。复算分别用[工程与规则](../tools/review-30.mjs)、[批次与交付凭据](../tools/review-batches.mjs)。收尾 `--check` 会[核对历史覆盖和链接](../tools/review-links.mjs)。

一句话生成、原局换手、两款七项对照、试玩记录和下轮任务用[离线工坊](../tools/review-showcase.mjs)。`node tools/review-showcase.mjs --rebuild <仓库外新目录>` 从两句原文重建，命令和依赖见[资产清单](review-3.0/assets.md)。隔离冒险试验用 [四类结算归因](../tools/tide-p0/causes.lua) 与 `lua53 tools/tide-p0/counterplay.lua --choices` 复查瞄准列相同但落点不同的反例。

从[问题与用例路由](../tools/iteration.mjs)开始。先看计划，再运行。需要模拟器时沿用下文的本机配置。这里不创建地图，也不改变正式玩法。

```powershell
node tools/iteration.mjs --list
node tools/iteration.mjs input space
node tools/iteration.mjs health --l0
node tools/iteration.mjs pair --run --jobs=2
node tools/iteration.mjs pair --audit .scratch/<上条产生的新目录>
node --test tools/iteration.test.mjs
```

- 13 类入口覆盖 37 组现役回放。可多选去重。共操的首轮为 4 个 L0 和 2 组 L1。新增用例时把主归属加到路由，`node tools/reuse-audit.mjs --check` 会查漏组、重复和未受管路径。定向首轮不替代完整 L0、界面 L2 或引擎 L3。
- [精确单测](../qxqy/run-l0.mjs)拒绝缺名与重名。[回放核对](../qxqy/quick-evidence.mjs)查结果、版本、图数、峰值、PNG、裁字和聊天预留，并对每组清单和图片按顺序留摘要。见[反例](../tools/iteration.test.mjs)。旧批次加 `--archive` 仅供复盘，缺摘要会单列。未指定主题时核对完整清单。审计不会执行证据目录内的命令。
- 同一源码仍须比对用例、依赖、资源和画布。用例或环境变化时重跑对应组。对话线索见[3.0 来源表](review-3.0/sources.md)。试玩结论另核操作者和设备记录。

## 潮汐星井单人玩法试验

### 武器动作与命中

[设计与试验边界](weapon-contact-20261224.md)对应独立[试演入口](../tools/tide-p0/school/swing.lua)和[判定及绘制](../tools/tide-p0/school/strike.lua)。沿用下方萌芽之旅的本机依赖、素材和 PC 战盘，固定重力，保留原有冒险进度。

- `lua53 tools/tide-p0/school/strike-check.lua` 运行[几何与状态检查](../tools/tide-p0/school/strike-check.lua)，覆盖相差一格、长柄遇洞、长距离点射与蓄力、横条逐列附着、碎冰、共享体力与恢复。
- `node tools/tide-p0/school/strike-capture.mjs` [回放 16 个样本](../tools/tide-p0/school/strike-capture.mjs)，输出目录记为 `$out`，位于 `.scratch/mega-cook-1224/bud/strike-<进程号>`。核对整屏图、shots.json 的命中日志及图元峰值、events.json 的切换与下移。各样本 30 Hz 手动时钟，负数帧含按下前和蓄力，正数从松开后计数。
- `node tools/tide-p0/school/strike-review.mjs $out` 从相同画布[排版原尺寸局部和慢放](../tools/tide-p0/school/strike-review.mjs)。`node tools/tide-p0/school/strike-film.mjs $out` 使用同一指纹重新输入并[录制整屏](../tools/tide-p0/school/strike-film.mjs)。输出在 `$out/review/`。Windows 下使用本机微软雅黑、模拟器的 @napi-rs/canvas 和 FFmpeg，后者可通过 `FFMPEG` 指定路径。

### 萌芽之旅 · 逐关教学

在项目目录运行 `node tools/tide-p0/school/run.mjs --open`，或双击[启动文件](../tools/tide-p0/school/run-player.cmd)。[启动器](../tools/tide-p0/school/run.mjs)只监听本机，使用现役 Lua 棋盘与网页模拟器，在内存中装配独立[教学入口](../tools/tide-p0/school/main.lua)。依赖本机千星模拟器、Lua 5.3、浏览器与已有的 `.scratch/mega-cook-1224/play/assets/`。最高开放关写到 `.scratch/mega-cook-1224/bud/unlocked.txt`，H 暂停可重选已开放关卡。无人值守用例使用独立进度。

[关卡](../tools/tide-p0/school/chapter.lua)按绽放、连结、接星、换人、后台、二段、碎冰、超绽放、爆发、涨潮排列。第 1、4、6、8 关依次加入纳西妲、哥伦比娅、甘雨、刻晴，第 11 关保留 14 星挑战。回看旧关时使用该关原定队伍。[操作回执](../tools/tide-p0/school/actions.lua)按实际结算记入 `bud/input`，其中 `ok` 表示操作是否生效，`progress` 是完成目标数。诊断蓄力时同时读取松手时长、档位、体力与剩余出手。关卡内预置水格延长附着时间时要同时限定元素量。提示直落时用整块投影检查接触。

- `lua53 tools/tide-p0/school/checks.lua` 走[正反输入](../tools/tide-p0/school/checks.lua)，与模拟器共用[十关输入](../tools/tide-p0/school/routes.txt)，每行一关。保留按住、释放间隔、落定和同步的时序，分别屏蔽普攻与重击、技能与爆发、换人、全部角色操作、水平移动与直落。对照列给出结局和目标进度。第 3 关只教接星，去掉角色操作仍应过关。第 10 关同样处理只达 1/5。变更关卡时先解释哪项选择变了，再更新对应断言。另测 14 星挑战、体力、失败和重试条件。
- `node tools/tide-p0/school/route.mjs` 经[模拟器回放](../tools/tide-p0/school/route.mjs)逐关操作，截图与日志保留在 `.scratch/mega-cook-1224/bud/route-<进程号>/`。检查截字和锁定入口，遇到断言失败查看同目录的 logs.json。
- `node tools/tide-p0/school/browser.mjs` 经[网页实测](../tools/tide-p0/school/browser.mjs)检查鼠标点射、键盘横移、刷新和进度文件。以上仅核验可达性与反馈，难度和趣味仍需玩家测试。

### 初版基线

**最后一手诊断**　`lua53 tools/tide-p0/counterplay.lua` 按[两个失败现场](../tools/tide-p0/counterplay.lua)分别插入一次操作与 0.1 秒等待。比较同一旧输入后缀能否活到原终局，再独立比较同一策略续玩的结局。加 `--scan` 枚举两局最后四手，每手 23 种按键与时机组合。调整的是诊断输入，不改游戏规则。

**整轮复算**　`node tools/review-30.mjs --check` 从冻结提交列出受管文件，核对历史汇总并重放上述探针、72 个挑战样本、10 关教学和 5 类武器。见[取数工具](../tools/review-30.mjs)、[快照](review-3.0/measurements.json)和[负例](../tools/review-30.test.mjs)。变更试验后用 `--out .scratch/新文件.json` 另存，保留旧基线。

在项目目录运行 `lua53 tools/tide-p0/checks.lua`，用同一开局核对翻转前后的瞄准列、高低蓄力、换人顺序、落点接星及两种通关路线。[输入与断言](../tools/tide-p0/checks.lua)调用[摆放策略](../tools/tide-p0/probe.lua)、[棋盘与潮汐规则](../tools/tide-p0/rules.lua)及[四人技能](../tools/tide-p0/skills.lua)。附加 `--sweep` 可对比 12 个种子，分别输出种子、策略、结局、落块、总星、消行、生命、浮星、爆发和无目标手数。先验证四种策略原样重放与原局的时间、得分和结局等八项一致。对 team 按键屏蔽 m、M、E、Q 时，旧 stripped 连同这些动作的时间一起删掉，timed 保留原等待和按住时长。两者均保留换人，不计无目标手数。结果用于核对固定路线对角色的依赖，无法推断真人胜率。此试验独立于正式入口，无需地图、素材和网页模拟器。

## 宣传视频

[3.0 宣传片的镜头与复剪记录](../art/release-3.0/README.md)区分真机截图、模拟器连续帧及剪辑特写。查四消练习的错位帧、四张壁纸分层、双人元素连锁和成片解码命令从这里进入。

## 单人代打与元素反馈

- **受伤残影**　`node qxqy/run-l0.mjs hp_trail` 检查大小伤害、连击、护盾、低血和重置。[三端回放](../qxqy/element-duel.mjs)的 `combo` 验当前生命立刻扣除，残影停留、收回、消失。录制时运行 `node qxqy/v14-entry.mjs --quick --suite=burgeon --hp-preview --out=.scratch/<新目录>/hits`，再用 [hp-preview](../qxqy/hp-preview.mjs) 的 `node qxqy/hp-preview.mjs .scratch/<新目录>/hits .scratch/<新目录>/hp.gif`，采自 PC 1600×900 实际按键回放，裁出对方血条放大两倍。预览首尾额外停留。检查橙色像素时排除左侧心形图标。

- **代打节奏**　`node qxqy/run-l0.mjs solo_takeover`。用[高盘用例](../tests-lua/solo_takeover_pace_test.lua)从开大开始分别数首次移动和落锁帧。再看普通对局消行、遇阻重算、按键接回。只看总块数会把时停和等待出块算进思考时间。
- **音效选型**　`node ../../scripts/py.mjs sfx-web/serve.py` 启动[反应试听页](http://127.0.0.1:8100/?profile=tetris-reactions)。点「用这个」会保存，确认定稿后再按 [choice.json](../sfx-web/choice.json) 的 `profiles["tetris-reactions"].slots` 对照 [audio.lua](../lua/tetris/audio.lua)。顶层 slots 保留旧方案。用 `node ../../scripts/py.mjs sfx-web/check.py` 在副本上验证，避免冲掉正在试听的配置。
- **音效回归**　[反应用例](../tests-lua/reaction_audio_test.lua)遍历 17 种配对及 5 个后续反应。运行 `node qxqy/quick-matrix.mjs .scratch/<新目录>/audio --jobs=4 ice combo volts audio`，检查 [PlayAudio2D 调用](../qxqy/element-duel.mjs)。单人电脑和手机都要先冻结再碎冰。联机三端感电各一次，接火后先超载再蒸发。房主的战斗快照每帧复制，跨帧去重用场次、轮次和事件序号。
- **同号与分支**　网页显示同号组数，已选满仍需核对共用对象。要验证独立选音，比较 16 个编号的去重数，直接回读 Save、Temp 及外置音效模块，逐项与用户确认的导出对应。回放 `hyper burgeon combo` 检查房主、客机和观战端的绽放、雷火追击、超载再蒸发。
- **画面**　[特效用例](../tests-lua/element_fx_test.lua)检查连锁间距、数字避让、镜像和控件数。回放增加 `burst mixed hyper solo`，查看同时命中、时停和草弹轨迹。新截图保留在本轮输出目录。

## 联机首页与实战角色动图

### 自选背景音乐

**v10.18 接入复盘**

| 容易遗漏的情况 | 下次检查入口 | 本次结果 |
| --- | --- | --- |
| 调序后旧档串歌，或进度高位污染心动值 | [个人档布局](../server-v14/tools/guide-archive/README.md)固定槽位，`node qxqy/run-l0.mjs music` | 含停止在内 1,873 种组合往返，保留其他字段 |
| 起播位置超出曲长，或者在服务端使用未通过校验的转换节点 | 用 [B 的起播表](../server-v14/tools/guide-archive/music-ir.mjs)及 `music-ir.test.mjs`，再回读候选 GIL | 校验通过的版本按 5 秒格取浮点秒数，覆盖 53 曲和越界请求 |
| 同一角色重复起播，其他玩家的回执改变当前歌 | [音乐回放](../qxqy/music-play.mjs)从真实客户端请求取存档，重新启动客户端并模拟回执 | 手机与 PC 恢复到不同曲目和秒数，打开当前角色详情未重发 |
| 字框通过但挡住底图标题，或短歌名通过而长歌名消失 | [外观联机回放](../qxqy/wallpaper-play.mjs)检查 4∶3 投票画面和锁定角色入口，[曲名测试](../tests-lua/music_test.lua)遍历 53 曲 | 投票条移到「仅观战」右侧，紧凑布局给文字预留内距 |

双击 [music-select.cmd](../tools/music-select.cmd) 或运行 `node tools/music-select.mjs --open`。它会启动或复用[本机千星音乐台](http://127.0.0.1:8101)，默认载入当前游戏歌单，再次进入恢复本地草稿。旧的静态选曲簿只存在原浏览器里，保留作历史对照。

1. 点右侧曲名直接听。用 `/` 搜曲名、编号或关键词，回车播第一条，空格暂停，↑ ↓ 切歌，F 收藏。选「听中段」和「快听 12 秒」可以连续比较筛选结果。
2. 左侧点歌名选替换位置，右侧点「用这个」。选「追加到末尾」可连续加入。点序号回听，箭头排序，Ctrl + Z 撤销。可复制方案分别试配，星标跨方案共享。
3. 「提交选择给 AI」把当前方案独立存到 `tools/music/local/choice.json`。用 `node tools/music-select.mjs --choice` 读提交时间和有序曲目。后续编辑只更新同目录的 `profiles.json`。页面可导出 Lua、JSON 和清单。采用时同步更新 `lua/tetris/music_catalog.lua` 和服务端 B 歌单分支，见下表。网页不改游戏。

[启动器](../tools/music-select.mjs)不带参数可前台运行。Windows 自动读启动器登记位置，也可用 `--game "游戏目录或 BeyondUGC"`。另开目录试运行时换 `--port`，同一工程仍共用草稿。关键词可通过 `--forge` 或 `GAME_FORGE_ROOT` 指定，缺少时仍可按曲名、编号、分类找歌。

[界面](../tools/music-select.html)与[播放器](../tools/music/app.js)由[本机服务](../tools/music/server.mjs)提供。[读取器](../tools/music/audio.mjs)只读 BeydMusic 包，按请求范围在内存解码。参考 [fengzhou0w0 的播放器](https://github.com/fengzhou0w0/miliastra-beydmusic-player) 的本机取曲方式与 [vgmstream](https://github.com/vgmstream/vgmstream) 的 PTADPCM 格式。[编号对照](../tools/music/tracks.json)基于该播放器的[曲目元数据](https://github.com/fengzhou0w0/miliastra-beydmusic-player/blob/main/data/meta.js)提取。更新时用 [index.mjs](../tools/music/index.mjs) 传入本地 meta.js 与新 JSON 路径，核对差异后更新。只使用数据字段，随项目保存的对照表不含音频。207 条本地流取整秒再转毫秒，188 条与现有 game-forge 逐项相符，另 19 条无该库关键词。

复测用 `node tools/music/test.mjs` 验证合成双声道、并发保存和提交隔离，加 `--live` 逐首核对 WAV 时长、中段采样及跳读。用 `node tools/music/e2e.mjs .scratch/新目录` 在独立 Chrome 中检查播放、键盘、快听、选曲、提交和刷新，截图写入新目录。两组测试均用临时配置。[服务测试](../tools/music/test.mjs)与[浏览器测试](../tools/music/e2e.mjs)只覆盖开发工具。

### 游戏内整幅动态壁纸（独立分支）

从「更多 → 角色壁纸」切换。默认保留首页双人和 AI 演示、联机及实战的原角色动画。选择已解锁的壁纸后，首页让出两块演示盘的位置，联机投票、单人和双盘沿用同一幅画。对局锁定镜头，保留眨眼及场景动作。沿用「角色动画」开关。

| 检查点 | 入口与判据 |
| --- | --- |
| 原画与拟合 | [整图拟合](../tools/wallpaper-landscape.mjs)用 `node tools/wallpaper-landscape.mjs --check` 从原画和清理层重算四份 Lua，核对全部笔画。需要 rustc 和模拟器 canvas。省略 `--check` 会更新四份笔画。保留场景，眼周细线和闭眼分别拟合。 |
| 进入与换图 | [构图](../lua/tetris/view_panorama.lua)、[动作](../lua/tetris/view_panorama_fx.lua)、[控件回归](../tests-lua/quick_panorama_test.lua)用 `node qxqy/run-l0.mjs quick_panorama`。默认美术预载 3000 个控件，整幅模式上限 4500，均含组根和停放层，另计游戏前景。同画布换整幅画保留 2779 个底图控件。每幅实战 180 帧检查底图零写入和零新建，停动后不重复写入。 |
| 解锁与存档 | [规则](../lua/tetris/core_wallpaper.lua)、[读写回归](../tests-lua/quick_wallpaper_test.lua)、[角色页](../tests-lua/quick_wallpaper_roster_test.lua)和[壁纸面板](../tests-lua/quick_wallpaper_panel_test.lua)用 `node qxqy/run-l0.mjs quick_wallpaper`。100 点解锁本角色的整图与头像。旧档只为当时合法装备的壁纸补发，解锁和装备分开验证。 |
| 青睐进度 | [积分](../lua/tetris/core_affinity.lua)和[用例](../tests-lua/quick_affinity_test.lua)用 `node qxqy/run-l0.mjs quick_affinity`。3784 第 25、31 局合计 665 秒、46 行、1915 伤害、296 回复、86 个非持续反应。持续操作且不加技能分时，任选一人得 60，其余得 0。另查主动换人、满点跳过、挂机、观战和技能归属。 |
| 头像细节 | [拟合工具](../tools/fit-quick.mjs)用 `node tools/fit-quick.mjs --portraits --check` 核对四张原图的追加细节。前 40 笔与双环共一层，另 42 笔同位同步，两层仍能借给首页。角色页的圆形大图再加 140 笔，纳西妲保留独立立绘。用 `node qxqy/run-l0.mjs quick_art` 守住预载量和边界。 |
| 联机切换 | [切换回放](../qxqy/wallpaper-play.mjs)用 `node qxqy/wallpaper-play.mjs .scratch/新目录`。零余额实际摆块，四人满额购买，异席回执、独立装备、切回默认、跨客户端重读和三对画布。投票中换图再投票，局中实点和键盘进角色后返回双盘。4∶3 要看清甘雨双眼，两个存取格与下一块都留在己方。 |
| 开窗动效 | `node qxqy/wallpaper-play.mjs .scratch/新目录 --motion` 用同一幅刻晴壁纸，在首页、角色、详情、音乐和说明各取 30 帧，逐帧比较场景变换，允许每秒 14 至 16 次更新。另查 PC 21∶9 手选甘雨写档、手机 16∶9 重读。页面重绘次数不能用作真机帧率。 |
| 音乐 | [曲目表](../lua/tetris/music_catalog.lua)、[播放器和固定档位](../lua/tetris/core_music.lua)、[播放条和面板](../lua/tetris/view_quick_music.lua)、[测试](../tests-lua/music_test.lua)用 `node qxqy/run-l0.mjs music`。改歌单时保留原槽位，按[个人档布局](../server-v14/tools/guide-archive/README.md)同步重建 [B](../server-v14/tools/guide-archive/music-ir.mjs)，用 [请求覆盖](../qxqy/music-ir.test.mjs) `node qxqy/music-ir.test.mjs 候选目录/run.json`。[两端操作](../qxqy/music-play.mjs)用 `node qxqy/music-play.mjs .scratch/新目录`，检查角色主题、全局下一曲、停止、顺播和两份实际发出的存档重进。声音及真实作用玩家另验。 |
| 早退与主动结算 | [制备](../server-v14/tools/early-exit/defer.mjs)及[合图后回读](../server-v14/tools/early-exit/verify.mjs)按[操作说明](../server-v14/tools/early-exit/README.md)执行。L1 的 `settle` 检查提交后五秒无回应须重新确认。 |
| 动态反馈 | [录制和编码](../qxqy/panorama-reel.mjs)用 `node qxqy/panorama-reel.mjs .scratch/新目录`。需要 ffmpeg，可用环境变量 `FFMPEG` 指定。打开输出目录的 `review.html`（[预览页源码](../qxqy/panorama-review.html)），切换四人 × 首页、投票、单人、双盘，逐帧检查 1280 × 720 手机模拟器原帧。读取 `panorama.json` 核对源码指纹。只查一种构图可执行 `node qxqy/companion-reel.mjs .scratch/新目录 --wallpaper=ganyu --scene=multi --frames=2`。 |

壁纸选择沿用[手册存档](../server-v14/tools/guide-archive/README.md)的 55、56、71 消息。order 的低 25 位保留原装备和最近五项，依赖发现编号 12 至 29。高位存储部分余额和头像。新增发现或调整编号前须重查编码与旧档往返。模拟器提供读写回执和房间快照，真机跨局存档、实际帧率须单独核验。见[整图复盘](retro-v1016-wallpaper.md)。

### 独立壁纸与试装

先看[离线画廊](../art/wallpapers/index.html)和[原画、参考图出处与动作](../art/wallpapers/README.md)。下列入口不写现役 Lua、模拟器存档或地图。

1. [检查完整循环](../tools/wallpaper-check.mjs)用 `node tools/wallpaper-check.mjs .scratch/wallpaper-review`。按原画像素检查首尾、跨界帧差与透明边。[导出视频](../tools/wallpaper-export.mjs)用 `node tools/wallpaper-export.mjs .scratch/wallpaper-movies`，后接角色英文名可单独输出。请用新的输出目录。
2. [控件拟合](../tools/wallpaper-fit.mjs)用 `node tools/wallpaper-fit.mjs`。需要本机 rustc 和模拟器的 canvas。拟合前剥离背景和五官，另外绘制眼神和眼睑。输出在 `.scratch/wallpaper-637e/fit/`。原图未变时可加 `--preview` 重画对照图。先检查 compare.png 中的眼睛、头顶剪影和首饰，再看 scales.png 的缩小效果。
3. [隔离试装](../tools/wallpaper-stage.mjs)用 `node tools/wallpaper-stage.mjs`。每次新建独立目录，检查四张原图散列，将[主页绘制](../tools/wallpaper-home.mjs)和对局绘制分别放入副本，重新运行模拟器。保留试装指纹与各画布标识。主页细节层位于演示棋盘上方，需避开盘面与悬浮方块。联机和实战只借用主页已有部件。单独看半身像无法检查按钮挡眼、头发压方块、构图裁切等问题。

### 现役版本

画角色前先核对[四人设定](characters-design.md)、[当前文案](../lua/tetris/copy.lua)和[原画来源与故事](../art/companions/README.md)。只照主页风格选人会漏掉角色身份。主页保留纳西妲与刻晴，联机投票和实战用甘雨、哥伦比娅。多人席位的随机头像另算。

- [甘雨](../tools/companion-left.mjs)与[哥伦比娅](../tools/companion-right.mjs)按各自原图坐标分层。[重新拟合](../tools/fit-companions.mjs)用 `node tools/fit-companions.mjs`，只核对[笔画数据](../lua/tetris/view_companion_art.lua)加 `--check`。需要本机 rustc 与模拟器的 canvas。
- [动作和构图](../lua/tetris/view_companions.lua)使用主页的 22 个挂点。进入实战时复用同一批控件，返回主页要还原颜色、图形、尺寸、位置与旋转。用[切换回归](../tests-lua/quick_alternate_test.lua)和[角色回归](../tests-lua/quick_companions_test.lua)核对。六人分工看 `six` 的搭档画面，检查甘雨双眼避开预览卡。平板看 `chat` 的 4∶3 画面，检查衣摆到达画布底部。
- [实景采样](../qxqy/companion-reel.mjs)在 1280 × 720 手机模拟器运行，以 15 帧/秒采一轮。多人用两个客户端转发输入与状态。执行以下命令后打开同目录的 `review.html`。[预览页](../qxqy/companion-review.html)可看原画、切场景和逐帧检查。[编码](../qxqy/actor-reel.mjs)检查完整变换，因为呼吸每 4 秒重复一次，只看纵坐标会漏判其他动作。角色循环 8 秒，对局计时和方块保留采样时的进度。

```sh
node qxqy/companion-reel.mjs .scratch/companions --frames=120
node qxqy/actor-reel.mjs .scratch/companions --companions
```

## v10.13 主页角色、暂停与退出

- [主页生成](../tools/quick-wallpaper.mjs)从[双人原图](../art/quick/actors.png)取左半边的纳西妲，刻晴用独立的[侧身原图](../art/quick/keqing-side.png)。[左侧分组](../tools/actor-left.mjs)和[右侧分组](../tools/actor-right.mjs)用各自原图的像素坐标。[输入与投影](../tools/fit-actors.mjs)用模拟器的 canvas 读取透明图，调用本地 rustc 编译[图元拟合器](../tools/fit-actors.rs)，输出到 1672 × 941 舞台。改人物跑 `node tools/fit-quick.mjs --wallpaper`，核对全表跑 `node tools/fit-quick.mjs --check`。上架图单独使用。
- [动画回归](../tests-lua/quick_actors_test.lua)测 504 帧的变换、眉眼层序、后台停更、复位和受击归属。[预载](../tests-lua/quick_art_test.lua)核算 21 个组根、各层和角色锚，合计 3,000。[切页复用](../tests-lua/quick_borrow_test.lua)验证 16 组闲置控件在主页绘制 1,275 笔细节，离开后可还原本职。精修层在方块之上，需留出运动范围。单机使用 `node qxqy/quick-motion-audit.mjs` 递归统计停用量。修改预载数量后同步核对 switch。
- [原画对照](../qxqy/actor-fidelity.mjs)运行 `node qxqy/actor-fidelity.mjs .scratch/新目录`，在关闭角色动画的静帧比对面部、发型和衣装的颜色与边缘。比较旧正脸和新侧身时使用 `旧目录 新目录 --front-baseline`，仅纳西妲有对应的两次数据。换姿势后刻晴只比较新画面与侧身图。
- [直接出图](../qxqy/shot-style.mjs)运行 `node qxqy/shot-style.mjs actors frame --fresh --out=.scratch/新目录`，从 1280 × 720 手机画布逐帧采样主页和施放，记录位置、旋转及缩放。施放前由测试键补充能量。[动图编码](../qxqy/actor-reel.mjs)运行 `node qxqy/actor-reel.mjs .scratch/新目录`，只编码模拟器原帧，帧率由采样步长决定。
- [局部对照](../qxqy/actor-closeup.html)由上面的动图编码命令输出为 `portraits.html`，与 `review.html` 互链。对同一静止帧运行 `node qxqy/actor-fidelity.mjs .scratch/新目录/base-rest.png .scratch/新目录/frame-rest.png`，从左至右核对原画、隐藏精修层的基础图元和完整图元。项目对照数据和玩家反馈处理见[发布前复核](release-v1013.md)。
- [暂停与教学](../qxqy/quick-pause.mjs)用 `--quick --suite=pause`。另用 `lone` 检查独自投票返回，`rewards` 检查手册成就，`demo` 检查主页动画开关。[提前退出候选](../server-v14/tools/early-exit/README.md)单独核验结算节点、执行边和数据边。模拟器不执行真实服务端图。

## v10.11 聊天标记与超宽屏

先从设备日志 f23 读 `canvas W×H` 及设备类型，再取同次全屏截图的窗口尺寸。宽屏居中时，窗口与画布每侧的距离为 `(窗口宽 − W × 窗口高 / H) / 2`。传入窗口宽度直接布局会掩盖漏边。以下用[出图工具](../qxqy/shot-style.mjs)复现 PC 和触屏首页。先将 `QXQY_SIMULATOR` 指向本机模拟器根目录。

```sh
node qxqy/run-l0.mjs quick_viewport
node qxqy/shot-style.mjs titlepc cur --fresh --viewport=2013.3332519531x899.99975585938@2560x1080 --out=.scratch/pc-window
node qxqy/shot-style.mjs title cur --fresh --viewport=1560x720@1560x720 --out=.scratch/touch-window
node qxqy/v14-entry.mjs --quick --suite=chat --out=.scratch/chat-new
```

- [画布测试](../tests-lua/quick_viewport_test.lua)查加载底色、远景底色和雾面。只给背景每侧多留画布高度的八分之一。棋盘与交互控件沿用原画布，翻页缩放也不改变聊天标记。上例 PC 左右各有约 72 像素在画布外，背景宽度应约 2686 像素。
- [聊天回放](../qxqy/v14-entry.mjs)覆盖七种画布、每种五个页面。透明底上向两侧各多查 `H/15` 的像素，检查图标仅一份、圆底在下、明暗可分、游戏热区不占左下角。素材按来源加载，按元素图标的最小 ID 过滤会漏掉 `100160`。
- 编辑器的跟随图片、系统聊天按钮和 Lua 前景提示属于三处。分别量取原生按钮中心，勿把图片的左下坐标当中心。模拟器只画 Lua 提示。正式游戏还要检查有没有双图标，在 PC 与触屏上点气泡中心能否打开原生聊天。

## v10.10 手册与存档

- 用 `node qxqy/quick-matrix.mjs .scratch/new-handbook --jobs=3 handbook lessons folio` 回放练习、等候阅读、时间变化和双槽交换。输出目录必须是新目录。
- `lua53 tests-lua/guide_archive_test.lua` 查晚回包与 29 个稳定编号。服务端生成和实图检查见[存档工具](../server-v14/tools/guide-archive/README.md)。
- `lua53 tools/ai-abyss.lua` 比较固定 31 局开头 30 手的堆高和空洞，不能代替对战胜率。

## 逐局复核元素收益

[四场 AI 死斗](element-duels-3778.md)列出按开局分段、核对触顶自损和各反应实际扣血的方法。用 `lua53 tools/element-playtest.lua --solo 64` 输出 64 局比生命死斗的双盘 CSV。可在修改前后各跑一次，按种子、盘号比对。用的是[固定策略和正常按键](../tools/element-playtest.lua)，与真人录像分开。

用 `lua53 tests-lua/element_area_test.lua` 检查[四格状态](../tests-lua/element_area_test.lua)的 448 组接触和同步。再用 `node qxqy/quick-matrix.mjs .scratch/area-new --jobs=4 quicken hyper burgeon grow ice` 按[实战按键](../qxqy/element-duel.mjs)核对三端的图标、亮格、追击和补格。v10.14 起日志里 `hyperHp`、`burgeonHp` 只统计各自草弹命中这一拍的实际入血，已包含于 `activeHp`，与命中引发的其他反应可能重叠。

## v10.00 元素经营与房间交互

[本版规则](multiplayer-rules-v1.md) · [数据分层与回放结论](retro-v1000-20261218.md)。以下命令从现役目录运行。模拟器输出放入新的实验目录，避免与旧版混图。

| 要验证的事 | 复跑入口 | 读数与边界 |
| --- | --- | --- |
| 真实对局、掉帧和反应来源 | `node ../../scripts/py.mjs tools/element-log.py <日志副本目录> --out <新结果.json>` | [日志提取](../tools/element-log.py)按 f3 分段。v10 每盘约 30 秒和收尾打一次累计值，`samples` 按 part/last 合并。每局各盘取最后一次完整采样，区分 closed、left、playing。多人只由房主写。没有这些行的旧日志不能推断反应率 |
| 日志分包 | `node ../../scripts/py.mjs tools/check-element-log.py` | [读写对照](../tools/check-element-log.py)用[真实 Lua 输出](../tests-lua/element_garden_test.lua)，抽去中段不串到下一盘。r_ 为主动，a_ 为空中，g_ 为受赠，pulse 另列。hp_ 只记录反应当下的实际入血，不能当全链总伤 |
| 收益与稀有度 | `lua53 tools/element-balance.lua 24` | [11 组试算](../tools/element-balance.lua)给出反应类别、送出和受赠、物理及元素入血。可在次数后给出含 lua/ 和 play.lua 的旧版已冻结目录。送达次数含空盘暂存后重试 |
| 换边与八人压力 | `lua53 tools/element-playtest.lua --duel 80`，`lua53 tools/element-playtest.lua --abyss 1 160` | [合法操作](../tools/element-playtest.lua)使用实际亮格估算落点。一个种子换边打两局比生命，另测八人轮换合作、对抗与死亡后按目标判胜 |
| 全部现役入口和移动聊天区 | `node qxqy/quick-matrix.mjs --list` 和 `node qxqy/quick-matrix.mjs .scratch/qa-new --jobs=5` | [入口清单](../qxqy/quick-play.mjs)供[并行回放](../qxqy/quick-matrix.mjs)和独立运行共用。开始前列全清单，按套件保存命令、截图、裁字和左下角像素检查。运行期间固定源码及提交。原生聊天点击仍需真机确认 |
| 试玩图册与视角检查 | `node qxqy/element-atlas.mjs --list`，完整回放后 `node qxqy/element-atlas.mjs .scratch/qa-new .scratch/qa-new/playtest.html`，再 `node qxqy/check-element-atlas.mjs .scratch/qa-new/playtest.html .scratch/qa-atlas` | [图册生成器](../qxqy/element-atlas.mjs)按[本版复现说明](../qxqy/element-atlas-v1000.json)选取 17 组里的 55 张图。[浏览器检查](../qxqy/check-element-atlas.mjs)在四种宽度逐一切换 57 个视角，查裁切、放大、快捷键和反馈草稿。默认 Edge，可指定 `ATLAS_BROWSER`。使用独立的新目录 |
| 受赠反冻和死斗判胜 | `node qxqy/quick-matrix.mjs .scratch/qa-rules --jobs=2 gift last` | [三端实按](../qxqy/element-duel.mjs)让消行方送出冰，比较三端生命、棋盘和整窗霜边。另一局由消行领先方先倒下，三端按目标判同一胜者 |
| 控件临时拒建与多轮返场 | `node qxqy/run-l0.mjs render_recovery`，`node qxqy/v14-entry.mjs --quick --suite=return --out=.scratch/review/return` | [拒建试验](../tests-lua/render_recovery_test.lua)和 6 次回首页比较同一时点。只证明恢复路径和模拟器读数，旧版真机尾帧的根因仍未知 |

## v9.00 元素对战与深渊死斗（历史回放）

进入当前玩法先从[试玩规则](multiplayer-rules-v1.md)、[元素表](element-reactions-v1.md)和[目标和共存复盘](retro-v900-20261218.md)核对目标。以下命令无需写真实地图。模拟器命令沿用本机 `QXQY_SIMULATOR`。

| 检验目标 | 入口 | 复测要点 |
| --- | --- | --- |
| 单人自然结算与重开 | `node qxqy/v14-entry.mjs --quick --suite=rounds --out=.scratch/v900/replay-rounds` | [三种模式](../qxqy/quick-play.mjs)覆盖教学、存取、长按、直落、帮助与重开。检查比消行的 AI 对局重开后仍是 2,000 血、目标保留，深渊入口仍解锁 |
| 整局和八人深渊 | `lua53 tools/element-playtest.lua 64`，另跑 `lua53 tools/element-playtest.lua --abyss 65 256` | [合法输入对局](../tools/element-playtest.lua)检查 11 组各 64 局及第 65 至 320 局不同节奏的八人深渊。看压行碰撞、第五格、孤立水雷与超时判胜，播种冲突另见[最小复现](../tests-lua/element_burst_test.lua) |
| 旧版图册 | 仅配合 v9 回放目录运行 `node qxqy/element-atlas.mjs <目录> <新文件.html> qxqy/element-atlas-v900.json` | [图册生成器](../qxqy/element-atlas.mjs)按[本次脚本指纹和画面](../qxqy/element-atlas-v900.json)核对 13 套的 46 张图，填入[离线模板](../qxqy/element-atlas.html)。版本变化另建说明文件作为第三个参数。已输出的 HTML 不覆盖 |
| 同格、接触与余量 | `lua53 tests-lua/element_gauge_test.lua` | [同格与相邻双目标](../tests-lua/element_gauge_test.lua)共用一次施加，换左右和放入顺序，检查 24 种接触、衰减分界、持续感电、扩散、飞石及多槽删除 |
| 感电分支 | `node qxqy/v14-entry.mjs --quick --suite=volts --out=.scratch/v900/volts` | [第 2 组按键](../qxqy/element-duel.mjs)自然打出 28 雷伤和同格水雷，等 6 秒再看 16。把套件和输出目录改为 `combo` 查接火、24 和 13 两个触点读数、合并 37、连同爆心飞出 7 格以及取消后跳 |
| 同一落点变两次反应 | `node qxqy/v14-entry.mjs --quick --suite=fresh --out=.scratch/v900/fresh` | 在 `mixed` 的同一草边等冰变淡，三端对比仅冻结和冻结加绽放。另用 `shield` 查 O 旋转、结晶和 65 点雷盾 |
| 选目标和开深渊 | `node qxqy/v14-entry.mjs --quick --suite=goals --out=.scratch/v900/goals` | [菜单实点](../qxqy/quick-play.mjs)含房主、来宾和观众，检查 5 种设置及过时预览回放。另用 `elements` 查休闲首个正式落块、教学不解锁、深渊入口和追踪 |
| 反应和压行 | `node qxqy/run-l0.mjs element_` | [17 对组合与衰减](../tests-lua/element_test.lua)、[5 种后续、实体与对方冻结](../tests-lua/element_tactics_test.lua)、[单人多消原行号](../tests-lua/element_solo_test.lua)、[按键与 AI 间隔](../tests-lua/element_pace_test.lua)、[草球与追踪](../tests-lua/element_burst_test.lua) |
| 联机与显示 | `lua53 tests-lua/element_wire_test.lua` | [迟入、丢包和八端负载](../tests-lua/element_wire_test.lua)及[协议](room-wire-v14.md)。[画面](../tests-lua/element_view_test.lua)、[动效](../tests-lua/element_fx_test.lua)、[发现记录](../tests-lua/element_discovery_test.lua)也在 L0 内 |
| 生命胜负与结算视角 | `node qxqy/v14-entry.mjs --quick --suite=finish --out=.scratch/v810/finish` | [合作及对抗](../qxqy/element-duel.mjs)让房主通过真实操作耗尽生命。队友或对手、房主、观众按同一队序核对分数和血量。对抗样例里较低分的一队获胜。点退出回单人，留房者回投票 |
| 单人抢先手 | `node qxqy/v14-entry.mjs --quick --suite=ice --out=.scratch/v810/ice` | [首局七手](element-reactions-v1.md#先用单人局试冻结)从更多进入限时挑战，过首块。键盘与触控分别检查第六手冻结 AI、第七手碎冰、恢复移动 |
| 对方活动块与出块等待 | `node qxqy/v14-entry.mjs --quick --suite=active --out=.scratch/ice/active` | [三端回放](../qxqy/element-duel.mjs)检查受控方按键结冰、进攻方与观战视角。比对 31、31-melt 和 32 的左下角，背景要连续。底色和边缘梯度从开局预留在棋盘下，聊天只避让前景冰晶和点击区。改用 `--suite=waiting` 和独立输出目录检查待出块、解冻不重放操作 |
| 选择草原核分支和超载 | `node qxqy/v14-entry.mjs --quick --suite=hyper --out=.scratch/v810/hyper` | 从同一套起手生成原核，接雷追击后由对手打出超载，三端查实格入盘。改用 `--suite=burgeon` 检查接火三路飞行。用 `--suite=grow` 从同一落点等 18 秒，扣除自然落地的 Z，三端都只增加第 5 列底格。首局序列见[两种摆法](element-reactions-v1.md#复现同一手的不同选择) |
| 合作大招 | `node qxqy/v14-entry.mjs --quick --suite=burst --out=.scratch/v8/burst` | [直接开局回放](../qxqy/quick-play.mjs)以真实按键完成 13 次落锁，三端查时停及藤蔓消退。另以 `--suite=elements` 检查死斗、局内生命与结算，`--suite=lessons` 检查 18 个发现页。各套输出目录分开 |
| 实际画布 | `node qxqy/shot-style.mjs all cur --fresh --out=.scratch/v8/style` | [风格出图](../qxqy/shot-style.mjs)内存构建当前源码，正式盘先过首块并查生命控件，解析静态 ID。8 张有手机和 PC，超宽屏另跑 `--quick --suite=switch` |
| 数值比较 | `lua53 tools/element-playtest.lua 32` | [固定策略跑局](../tools/element-playtest.lua)每种情境 32 局，改为 64 共 704 局。可选第二参数只覆盖模拟限时生命，第三参数给两人组加思考时间，单位十分秒。统计每种目标与比生命相反或平局的次数。关注首反应时间、草球实际补行、救场次数与分区策略差异。数值是模型样本 |

## 直接开局与高精度拟合

[对局背景拟合与验收](quick-play.md#对局背景拟合与验收)从实际单人回放评估颜色和轮廓。[远景轮廓](../tools/fit-vista.mjs)在构建时固定树枝、拱桥、穹顶和瀑布。换原稿先对齐坐标，再核对预载量和单人可见量。头像采样以白圈定位，兼容为聊天区右移后的投票页。

[三千控件拟合](quick-play.md#三千控件拟合)沿用 v7.08 预载口径，增加低贡献笔触重分配、标题留白、晶石轮廓和两张卡片的人脸对照。

[离线拟合器](../tools/fit-primitives.rs)由 [fit-quick](../tools/fit-quick.mjs) 调用，运行 `node tools/fit-quick.mjs --check` 重算全部图元。[预载回归](../tests-lua/quick_art_test.lua)核对三种画布的总量、共用底景和笔画边界。用 [budget-review](../qxqy/budget-review.mjs) 生成滑动对比时会调用[实拍采样](../qxqy/fit-quality.mjs)，逐张匹配八个头像并保存同区域误差。上轮命令与计数范围见[五千控件拟合](quick-play.md#五千控件拟合)。

用 [横移审计](../qxqy/quick-motion-audit.mjs) 跑 `node qxqy/quick-motion-audit.mjs --detail`。单人触屏回放区分点按、长按起点和连发，列出脚本请求的创建、销毁、位置写入数和两组位移。用来定位可以合并的调用，手机帧率与触摸延迟需另测。

v7.05 的[声画回放](../qxqy/quick-play.mjs)用 `--suite=audio` 读模拟器原生动效与声音事件，`multi` 看两端消行，`demo` 看双盘及退出，`switch` 看快速按键。先核对[试听页当前配置](../sfx-web/profiles.json)和[事件音表](../lua/tetris/audio.lua)，动效 ID 与尺寸在 [QUICK.motion](../lua/tetris/config.lua)，真机准备和触发判据见[直接开局](quick-play.md)。

v7.04 的[常驻美术对照页](../qxqy/budget-review.mjs)读取旧版与当前版的回放目录，校验指纹、控件总量和裁字记录。[复跑命令](quick-play.md)包含 `--suite=rewards`，比照[成就与石块原稿](../art/quick/rewards.png)检查三档稀有度和障碍行。[本地音效服务](../sfx-web/serve.py)允许多条试听连接同时打开，保存操作串行执行。

v7.03 的[预热、直落与共同四消](quick-play.md)用 `--suite=switch` 复查首次进局与返回，`--suite=multi` 和 `--suite=crowd` 分别验证一组和三组共同消行。[声画事件测试](../tests-lua/quick_fx_test.lua)验证落地、原盘消行位置、飞星和镜像端音序。

v7.02 的[技能与操作四屏对照](../qxqy/folio-review.mjs)以[设计板](../art/quick/folio.png)和同一指纹的模拟器截图为输入。[复现命令](quick-play.md)包含 `--suite=folio` 的实点翻页、`--suite=keys` 的单键操作、主回放的连续施放采样和六端联动。[布局回归](../tests-lua/quick_layout_test.lua)覆盖预览卡、键帽、宽盘接管和观战。

v7.01 的首页、投票、多人第一块、观战与重开用 [直接开局回放](../qxqy/quick-play.mjs)。命令为 `node qxqy/v14-entry.mjs --quick --out=.scratch/q16/shots`，六端联动另加 `--suite=crowd` 并把输出换到 `.scratch/q16/crowd`。首页双 AI 的音效与动画用 `--suite=demo`，同时核对[演示逻辑回归](../tests-lua/exhibition_test.lua)。[复现与复盘](quick-play.md)列出[拟合构建器](../tools/fit-quick.mjs)、[九屏对照](../qxqy/quick-review.mjs)、[首块与投票回归](../tests-lua/quick_play_test.lua)及真机待验范围。下表涉及旧首页、选座、邀请、分步引导的界面回放按 v14 历史版使用。v8.10、v9.00 和 v10.00 开发时实测，独立参数 `--dock`、`--signals`、`--mirror`、`--endless` 和 `--multi` 都会查找旧页面控件。现役客户端入口回放使用 `--quick --suite=multi` 等上表命令。旧版路径的断言只在对应历史基线上评估。

## 先按问题找入口

在 Windows 上先设置 `$env:QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator'`（其他机器换成含 `studio/index.js` 的模拟器根目录）。风格出图未设置时会回退到旧的 `/home/h`；验当前源码需加 `--fresh`，避免读到上次导出的存档。每组使用独立输出目录，核对回放和本次交付的模块指纹一致。

| 想做什么 | 第一步 | 结果怎么看 / 从哪提炼 |
|---|---|---|
| 分工传话、投票确认、软降与 AI 镜像 | `node qxqy/v14-entry.mjs --signals --out=.scratch/<任务>/signals` | [双端实点](../qxqy/v14-entry.mjs)查两端首页精灵位移、灰键屏幕操作、请求与稍后、声音事件、抬键停发、两块屏幕上的 AI 中间列。模拟服务端转发，不证明真机听感。[七键和跨组反例](../tests-lua/court_v14_test.lua)、[投票改投与撤回](../tests-lua/cta_event_test.lua)。|
| AI 动作合法性与手感 | `node qxqy/run-l0.mjs arena_ai`，再跑 `solo_soft_hold` / `ui_spring` | [AI 轨迹](../tests-lua/arena_ai_steps_test.lua)对照每拍旋转、单格移动、碰撞与硬降分；[单人按住](../tests-lua/solo_soft_hold_test.lua)含切屏漏松手；[胶囊回弹](../tests-lua/ui_spring_test.lua)验证底形回稳、热区恒定。|
| 首页、最小化、偏好、邀请与个人退房 | `node qxqy/v14-entry.mjs --ux --out=.scratch/<任务>/ux` | [真控件回放](../qxqy/v14-entry.mjs)含迟到成员、观战改参赛、结算收到邀请、悬浮窗及本机禁入。另跑 `--dock` 看基础房间。|
| 联机限时/无尽切换 | `node qxqy/run-l0.mjs endless`、`node qxqy/v14-entry.mjs --endless --out=.scratch/<任务>/endless` | [时钟与长局](../tests-lua/endless_test.lua)减慢重力及 AI 隔离 180 秒边界，检查 360 秒后顶死与长局字段；[双端实点](../qxqy/v14-entry.mjs)测预览乱序、丢包、重开与新房重置。服务端按模型转发。|
| 组队、我准备好了、邀请提示 | `node qxqy/run-l0.mjs cta_event`，再分别跑 `--endless`、`--practice`、`--dock`、`--ux` | [箭头与顶栏](../tests-lua/cta_event_test.lua)查几何、层序和热区。模拟器跨帧测实际控件横移，核邀请弹出与过期、准备期时长及开赛收回。|
| 单机代打消行与合作 AI | `node qxqy/run-l0.mjs takeover`、`node qxqy/run-l0.mjs arena_ai` | [单机逐帧](../tests-lua/solo_takeover_gravity_test.lua)区分搜索、等待和行动；[单人主链](../tests-lua/solo_takeover_clear_test.lua)用非满行标记区分额外清底和重复计分；[天赋双实现](../tests-lua/nahida_takeover_clear_test.lua)核手动与对战；[合作重力](../tests-lua/arena_ai_gravity_test.lua)核思考帧与锁定，[固定种子](../tests-lua/arena_ai_wall_test.lua)核节奏、消行与硬降分。|
| 练习与单机手机体验 | 分别运行 `node qxqy/v14-entry.mjs --practice`、`node qxqy/v14-entry.mjs --solo`，按需加不同的 `--out=目录` | 内存构建；查角色可用动作、技能详情、演出和倒计时，单机用例核对练习与正式局。`node qxqy/shot-style.mjs all cur --fresh --out=.scratch/<任务>/style` 不覆盖旧存档和历史图片。|
| 左墙偏格、最右列丢色、全量时白盘 | `node qxqy/v14-entry.mjs --mirror --out=.scratch/<任务>/mirror`；`node qxqy/run-l0.mjs sync_` | PC 与手机逐格对照右侧锁定、左墙 Z 与竖 I、投影和丢包恢复。[独立位向量](../tests-lua/arena_row_test.lua)防两端同错；[批次回放](../tests-lua/sync_v692_test.lua)验证模型，不能证明真机频率。另跑下方声画用例，不能以减少反馈换取包数。|
| 哪一秒、哪张图或哪个节点最贵 | `node ../../scripts/py.mjs tools/room_perf.py <冻结目录> --out <输出目录> --replay <事件.json>` | [负载统计](../tools/room_perf.py)和[合成用例](../tools/room_perf_test.py)来自 `v691-logs`。输入校验、场景分账、节点家族、按秒缺值和复测口径见[减负复盘](perf-v691.md)。|
| 多人画面与单人差异 | `node qxqy/arena-visual.mjs`，再 `node qxqy/arena-visual-wiring.mjs` | [出图](../qxqy/arena-visual.mjs)用[场景](../qxqy/arena-visual-scene.lua)和正式单人局并排；[接线](../qxqy/arena-visual-wiring.mjs)检查主机与镜像的队分和焦点组 HUD。[几何用例](../tests-lua/arena_visual_test.lua)来自 `v691-art`。|
| 操作无声、消行或落地不动 | `node qxqy/arena-feedback.mjs` | [双端回放](../qxqy/arena-feedback.mjs)和[逻辑用例](../tests-lua/arena_feedback_test.lua)来自 `v691-feedback`。看声音编号、实例出现与过期、抖动位移和出站包。帮手脚本转发，不代表游戏实跑。|
| 赛场多轮回归 | `node qxqy/v14-entry.mjs --multi --out=.scratch/<任务>/multi` | [多端入口](../qxqy/v14-entry.mjs)和 `--dock` 都内存构建当前 Lua，不读旧存档。八个客户端四轮，检查合作、对抗、观战和重连。|
| 改完 Lua 先验收 | `node qxqy/run-l0.mjs`；单项可加文件名子串，例如 `arena_` | [默认入口](../qxqy/run-l0.mjs)自动发现 `tests-lua/` 下的 `*_test.lua`、`*_audit.lua`；需要 Lua 5.3，可设 `LUA_BIN`。不执行服务端图。 |
| 双人只见自己、邀请发错人 | `node qxqy/v14-entry.mjs --dock`；需要图再加 `--out=.scratch/<任务>/dock` | [入口回放](../qxqy/v14-entry.mjs)用 `QXQY_SIMULATOR` 指向模拟器根，内存构建，不依赖旧 save。PC 先一人开窗，手机收到双人帧后再开；重开、点邀请、查 42→45 与 58。来自 `pair3740`，不能用已组队的 `--multi` 代替。 |
| 组队、身份、同步出错 | [房间协议](room-wire-v14.md) → [房间控制器](../lua/tetris/scr_room.lua) → [房间用例](../tests-lua/room_v14_test.lua) | 从 `v14-room/WIRE.md`、`API.md` 校正。先分成员/参赛者，再看相同版本四包。名字不是在线登记；不要反转旧壳的禁单机标记。 |
| 棋盘越界、多人同盘重叠、掉线后卡住 | `node qxqy/run-l0.mjs arena_fuzz` | [固定种子压测](../tests-lua/arena_fuzz_test.lua)来自 `v14-arena/fuzz.lua`。9 种阵容 × 6 局，每步查棋盘、活动块与结算。末组离线可能立即结算，后续 step 拒绝是预期。失败按 cfg/rep/step 从头复跑。 |
| 赛场视图与真实快照不一致 | `node qxqy/run-l0.mjs arena_court` | [集成用例](../tests-lua/arena_court_test.lua)来自 `v14-court/integration_arena.lua`。真实引擎驱动 2/8 人合作、1v1、3v3、4v4；核对组卡、列宽、观战无操作区、关注与标记。纯 Lua，不是设备截图。 |
| 比赛包量过大 | `lua53 tests-lua/sync_v14_test.lua`（或本机 Lua 5.3 路径） | [同步预算断言](../tests-lua/sync_v14_test.lua)打印 `LOAD`；默认入口只摘末行。[容量与实测口径](multiplayer-capacity-20261214.md)来自 `v14-sync/load-budget.md`。包数不是实机 f6。 |
| 教学完成后又出现 | [独立练习盘](../lua/tetris/core_guide.lua) → [会话接线](../lua/tetris/scr_session.lua) → [教学用例](../tests-lua/guide_v14_test.lua) | 练习盘与单机原盘隔离。38 上报和 63.e 仍依赖已移除的成就 7–9；单局测试不能证明跨局解锁。 |
| 客户端发布前后检查 | [成就规格](../qxqy/v14-achievements.mjs)只保留现有条目；`node qxqy/v14-readback.mjs <候选> <回读地图> <对应Temp> <注入版脚本目录>` | 每关普通成就最多 5 个，隐藏项也占位。本图保留 2–6，不能用旧 8 条候选。检查四图挂载、三张房间相关图的连线、两份地图一致和内外源码。来自 `v690`，不是写回命令。 |

## 已有日志怎么复用

从仓库根执行（输入为已冻结副本，**不要求为此开启全量日志**）：

```bash
node scripts/py.mjs workspace/tetris/tools/room_log.py <冻结日志.gia>
node scripts/py.mjs workspace/tetris/tools/room_log_test.py
```

- [只读报告](../tools/room_log.py)把 `pair3740` 的多份探针合成一个入口，沿用仓库 `debug-log-investigator` 的 GIA 解码器。输出到标准输出，不抄昵称或日志正文。无房间证据时退出 2；[合成用例](../tools/room_log_test.py)不需要原件。
- 当前只识别本项目四图中 B 的 10 整数入站和 C 同记录内的 60–63；**按收件人集齐**，同一发布去重。`memberIdsAndPlayerCount` 的 `1,5 / 0` 表示 P1、P5 在线且未参赛。空表不是零人。缺包或分歧看 `incompleteOrDisagree`，再查对应原帧。`roomOpenRecordMembers` 是 v6.90 主动开窗时客户端读数，不等于服务器发布次数。
- 自动按 f3 秒数回退估算分界，把两次计时之间的无秒段归到下一局。用启动行复核；有误可重复给 `--cut N` 指定每个后续会话首条记录（从 0 编号）。3740 手工切点是 `--cut 1504`，不是首个新秒所在的 1720。
- `f6`、`byGraph` 只加已记录的负载；无时间的记录不进 `peakSecLoad`。`f6Missing` 单列，未观测值不是 0。`emptyHelloRecordF6` 是含空 40 的整条 B 记录合计，不是发送函数自身消耗，更不是预计降幅。`tickPeak` 是 f22 同秒最大打印数，不能直接判定时钟重复启动或踢出原因。

## 每轮收尾：让下一位能复跑

1. **先查，再新建。** `node tools/reuse-audit.mjs` 汇总 `.scratch/`、`.gsts/`、`server-v14/.scratch/` 的候选；追加片段如 `v14-sync` 列具体路径。[盘点器](../tools/reuse-audit.mjs)只列文件名，不执行旧脚本。`tracked` 为已受管，`notes/code` 为本地候选，排除了常见镜像、备份及非代码产物；不是全量清单或删除许可。
2. **只留一份正式实现。** 实验集中在 `.scratch/<任务>/`。复用前先比正式版本。通用逻辑放 `tools/`，模拟器入口放 `qxqy/`，可重复用例进 `tests-lua/`。去掉机器路径、旧版本硬编码和对隐藏副本的依赖；保留失败判据和最小脱敏输入。已有入口就扩充，不复制整套。
3. **沉淀结论。** 新工具在上表加一行：问题、入口、判据、来源与不能证明什么。协议改动更新协议页；版本、样本指纹、未验项只在交接首节记。涉及新链接时精确暂存后跑 `node tools/reuse-audit.mjs --check`，同时检查目标存在、在 Git 索引里且不回链隐藏实验。
4. **保留原件，不默认清理。** 地图、玩家资料、日志、发布快照、部署/恢复脚本与历史截图留原位，按需登记路径、摘要或散列。`mp-proto` 有受管原型，不是生产源；`headcheck` 是较旧测试副本；`v14-home/sim` 是模拟器镜像。`.gsts` 中 `fix-*`、`split3054` 中写回脚本不可按名称直接运行。未甄别的探针保留候选身份。
