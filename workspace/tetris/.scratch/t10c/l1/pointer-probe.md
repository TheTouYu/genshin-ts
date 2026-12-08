# L1 模拟器：指针/点击事件速查 + 可跑探针（T10c 侦察）

工程 workspace/tetris，模拟器根 H:/@home/h/miliastra-beyond-simulator，2026-12-08 实测。证据行号 = 模拟器源码（studio/、client/lua-runtime/）与工程 lua/ 的真实行号。

## 0. 真实命令与输出

```bash
export QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator'   # build.mjs:11 / runner.mjs:9 认这个变量
node qxqy/build.mjs                            # 1~2s，产出 tetris.save.json（L1 的输入；含 luac5.3 干跑闸门）
node qxqy/runner.mjs 85-entry 43-help          # 官方入口：跑 tests/*.json（子串过滤）
node .scratch/t10c/l1/probe-run.mjs .scratch/t10c/l1/probe-1-move-down-up.json   # 探针（同一份 tetris.save.json）
```

实测输出：

```
$ QXQY_SIMULATOR=... node qxqy/runner.mjs 85-entry 43-help
PASS 43-help-click.json  (4 断言)  audio: 50872x1
PASS 85-entry-card-hover.json  (2 断言)  audio: 50870x2 50872x1
2/2 用例通过，3.1s

$ QXQY_SIMULATOR=... node .scratch/t10c/l1/probe-run.mjs probe-1..probe-4
PASS probe-1 move+down+up：标题屏说明入口卡（hit/cursor tpl）三步点击 -> CursorClick  (4 断言, frame=84)
  - ok  log@0.7 期望=null 实得=entry hover help
  - ok  control@0.8 期望=null 实得=true                # menuHelpZone.pressed
  - ok  log@1.2 期望=null 实得=menu help card tap      # 只接 CursorClick 的那个回调
  - ok  log@1.4 期望=null 实得=guide help on n=
PASS probe-2 move+down（不抬）：pressed=true 但 CursorClick 不触发  (2 断言, frame=72)
  - ok  control@0.8 实得=true    - ok  lua@1.2 实得=true   # return not query.logContains(...)
PASS probe-3 kind=click 单事件：play.click(name) -> SimulateCursorClick（Down/Up/Click 三连发）  (2 断言, frame=84)
PASS probe-4 move+down+（在别处）up：down 落在热区、up 不落回 => 无 CursorClick  (3 断言, frame=84)

（四例完整原文见 probe-output.txt）
```

踩坑预警：which luac5.3 在本机 MSYS shim 下查不到，但它在 Windows PATH（E:/tools/lua53），node 的 spawnSync 找得到 —— build.mjs 的 Lua 5.3 编译闸门是过的，别被 which 骗了。

## 1. event kind 全表（studio/autotest/format.js:5 + runner.js:10-21）

| kind | payload 字段（format.js 归一化） | 备注 |
| --- | --- | --- |
| pointer | type 取 move/down/up/click/wheel/cancel（默认 click）；x,y 必填有限数；wheel 另有 deltaX/deltaY（默认 0） | 顶层可直接写 type/x/y/deltaX/deltaY（format.js:23-33）；只有 x/y 被强校验 |
| key | typeName（也接受 payload.key / raw.typeName / raw.key） | 空则报错（format.js:34-36） |
| click | name（控件名） | 按名字找控件，不走坐标（format.js:37-39） |
| pause / resume | 无 | play.pause() / play.resume() |
| serverSet | entityType, name, value（默认 null） | 服务端变量（format.js:40-45） |
| serverSend | name, params(数组,默认[]), target(默认 PlayerSelf) | 服务端信号（format.js:46-50） |
| view | playerIndex 1..8（或 viewPlayerIndex） | 切观察席（format.js:51-53） |

每个事件：t（秒，float）、source（默认 user）。用例顶层：format=qxqy-autotest / version / name / dt（默认 1/30，format.js:3）/ canvasId / playerCount / events / asserts；runner 额外认 audioExpect / audioExclude（runner.mjs:45-58）；也可用 queue / steps 数组（do:pointer|step|...，format.js:104-126）。runner 对每条用例新建一个 studio（runner.mjs:34-37），退出码=有失败则 1。

### 坐标口径：左下原点、y 向上、画布 0..W / 0..H

- studio/ui/layout.js:280-292 canvasBox：left=0, bottom=0, top=height, centerY=height/2 —— 画布空间就是左下原点。
- studio/play/session.js:904-937 hitPlayControl 用它做命中，判据 local.y >= box.bottom 且 <= box.top（y 向上）。
- tests/85 note 写「指针坐标左下原点（D766）」；tests/89 note 给换算：键心逻辑 (612,-272) → pointer (1412,178) = 800+612 / 450-272（pc-16-9 = 1600x900）。
- 本探针闭环：逻辑 (589,303)（标题屏说明入口卡）写成 pointer (1389,753) → menuHelpZone.pressed=true 且 CursorClick 回调打出 menu help card tap。
- 画布尺寸（studio/constants.js:14,34）：pc-16-9 = 1600x900，mobile-16-9 = 1280x720。写坐标口诀：画布中心 + 逻辑偏移。

## 2. 指针事件到控件回调的链路

```
runner.mjs:37  studio.playRunCase(case,{canvasId})
  studio/index.js:1192-1202  playRunCase -> playStart + replayCase(playAdapter(session))
    studio/autotest/runner.js:12  play.pointer(payload.type, payload.x, payload.y, payload)
      studio/play/session.js:1002  injectPlayPointer
        move :1025-1063  hitPlayControl 命中 -> CursorExit/CursorEnter（:1030-1031，命中变化才发）
        down :1078-1102  setPressed(true) + injectCursor(hit, CursorDown)（:1100）
        up   :1104-1126  injectCursor(down, CursorUp)（:1113）-> hit===down 且非拖拽 才 CursorClick（:1116-1117）
        click:1128-1131  = down+up（silent，不重复记 history），仍走坐标命中
          runtime.injectCursor（client/lua-runtime/src/runtime.js:1503-1508）
            scene.js:488-492 emitCursor -> control.emitCursor -> AddCursorEventListener 注册的 Lua 闭包（scene.js:465）
```

- 不经过 platform.lua 的 mock：L1 里 main.lua:6046 走 PLATFORM_M.new({ game=game, root=root, templates=TPL_GUIDS })（mock=false 支），platform.lua 在这条路上只做 ctl:AddCursorEventListener（platform.lua:492-506，真机枚举值/模拟器字符串双形态回退）与记账。mock=true 那支只在 L0（tests-lua headless）用（platform.lua:12-13,163-166）。
- tpl=hit（cursor 类）能收到 Up/Click：硬条件是控件类必须支持 AddCursorEventListener —— scene.js:64-74 KIND_METHODS 只给 button/cursor 两类（image/textbox 没有），本工程 hit 模板就是 kind=cursor（config.lua:21-27；build.mjs 的 addTemplate kind=cursor name=hit）。命中另一前提 session.js:865-871 acceptsPlayPointer：cursor 类只要 raycastTarget !== false（默认 true）。
- 有一道静默闸门：emitCursor 开头 if (!this.runtime.cursorEventsEnabled(this)) return（scene.js:489），而 cursorEventsEnabled（runtime.js:167-172）要求祖先里有 container 的 showCursor === true。本工程靠 main.lua:5992 root.showCursor = true 满足；宿主漏这一行则所有 cursor 事件静默丢弃、不报错。
- 鼠标「点击」= 3 条事件（move, down, up），且 down/up 必须落在同一个控件；kind=click 是 1 条事件的简写，但只对 button/cursor 按名字生效（session.js:803-807 -> SimulateCursorClick，scene.js:481-487 直接连发 Down/Up/Click，事件数据 x=y=0），且不校验坐标。
  - 反证：probe-2（只 down 不 up）= pressed 变 true 但无 Click；probe-4（up 落在别处）= 无 Click；down/up 之间位移 >5px 会被判成拖拽、同样不出 Click（session.js:1059-1065 的 5px slop）。

## 3. 断言能力（studio/autotest/assert.js）

6 种 kind：log / control / var / signal / tree / lua（format.js:6）。

- control（assert.js:102-110）：字段 id 或 name、field、equals。field 从快照节点上读并支持点号路径（assert.js:24-34，control.box 兜底）。快照字段全集见 session.js:99-178：id/name/kind/active/visible/activeInHierarchy/raycastTarget/interactable/pressed/anchoredPositionX,Y/sizeDeltaX,Y/localScaleX,Y,Z/localRotationZ/text/fontSize/fontColor/bgColor/textLayout(+textLayout.fits)/imageColor/imageId/imageSource/primitive/fillAmount/box.{left,bottom,width,height}/children。equals 是 JSON 深比较；字段不存在=undefined 即不相等。
- log（assert.js:89-101）：contains、source=client|server、可选 level —— 这是断「回调副作用」最直接的路：回调里 print 的字符串（如 menu help card tap）跑在被测栈里，断言只读累积日志；runner 失败时会打印客户端日志尾部（runner.mjs:86）。本探针 4 例全靠它。
- var / signal：读服务端变量/信号（serverSet / serverSend 的产物）；tree：按名判在/不在。
- lua（assert.js:136-154）：脚本全局表名是 query（runtime.js:1581 lua_setglobal），可用 query.var/logs/logContains/serverLogs/serverLogContains/control/signals；return false 或 return nil 判失败，返回字符串当诊断信息。否定断言写法：return not query.logContains(...)（探针 2/4 用到）。
- 坑：query.control(name) 只暴露 20 个白名单字段（assert.js:53-81，没有 box.*、raycastTarget 等），要读这些必须走 JSON 的 kind=control。

## 4. 探针清单与最小写法

- probe-run.mjs：与 runner.mjs 同一条路径（createStudio(tetris.save.json) -> playRunCase），差别只在用例从探针目录读 —— runner.mjs 的 caseDir 写死 tests/，而探针不许写进 tests/。
- probe-1-move-down-up.json：3 事件点击 -> CursorClick（4 断言，任务要的最小探针）。
- probe-2-down-only.json：只 down 不 up -> pressed=true 但无 CursorClick。
- probe-3-click-event.json：kind=click 单事件 -> 同样打出 menu help card tap。
- probe-4-up-elsewhere.json：up 落点不同 -> 无 CursorClick。
- probe-output.txt：四例的真实输出。

最小点击写法（用例片段，pc-16-9 上点标题屏「说明」入口卡）：

```json
{ "t": 0.6,  "kind": "pointer", "type": "move", "x": 1389, "y": 753 },
{ "t": 0.75, "kind": "pointer", "type": "down", "x": 1389, "y": 753 },
{ "t": 0.9,  "kind": "pointer", "type": "up",   "x": 1389, "y": 753 }
```

断言写法：{"at":1.2,"kind":"log","contains":"menu help card tap","source":"client"}；断状态：{"at":0.8,"kind":"control","name":"menuHelpZone","field":"pressed","equals":true}。

## 5. 坑（都踩过或有反证）

1. 坐标：左下原点、y 向上、画布 WxH；用「画布中心 + 逻辑偏移」。写成上原点会把点击落到镜像位置（历史事故见 controls.lua:129-133 的注释）。
2. 同一个「点击」，不同控件接的事件不同：标题入口卡只把 CursorClick 接到 onHelp（view_title.lua:567-574 的 clickOnly），而 ui.lua 的胶囊键是在 CursorDown 里 dispatch（ui.lua:818-825 打 phone tap <id>）。写断言前先看绑定的事件名，别假设「点击 = Click」。
3. down/up 必须同控件；中间位移 >5px 变拖拽即无 Click（session.js:1059-1065）。
4. showCursor 闸门：祖先 container 没 showCursor=true 则 cursor 事件全静默（runtime.js:167-172）。
5. image 类控件收不到 cursor 事件（KIND_METHODS 白名单，scene.js:64-74）—— 要用 cursor 模板（本工程 hit）。
6. 断言失败会提前结束用例（runner.js:64-72 第一条失败即 return），后面的断言不跑；排查先看第一条。
7. lua 断言的全局表是 query，不是别的名字；写成 x.logContains 会报 attempt to index a nil value (global x)（本探针第一版就是这么挂的）。
8. which luac5.3 在本机 MSYS shim 下查不到 —— node spawnSync 正常，build 能过。

## 6. 边界（未验证）

- 只用 pc-16-9 + 标题屏跑过；mobile-16-9 要按 1280x720 重算坐标（口诀同上）。
- wheel / cancel 两类 pointer 没跑（wheel 在 session.js:1011-1018、cancel 在 :1020-1023）。
- 真机（L3）的 cursor 派发未验；本篇只证明模拟器（L1）行为。

