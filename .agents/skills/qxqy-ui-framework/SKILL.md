---
name: qxqy-ui-framework
description: 千星 2D 声明式 UI 的搭建与排障。做紧凑小游戏、复用方块大战框架、设计多屏与动效、处理层序遮盖、文字裁切、热区失配、控件复用或低成本复现 UI 缺陷时使用。
---

# qxqy-ui 声明式 UI

先读 [框架](../../../frameworks/qxqy-ui/README.md)。新游戏按[一句话制作与验收](../../../frameworks/qxqy-ui/templates/README.md)生成或做定制玩法。参考实现为 `workspace/tetris`。原生模板用平台适配器接引擎，浏览器共用规则和图元。

- 写屏必查 [文字、热区与 L1–L6](references/node-checks.md)。动效实点后验启动、峰值、收尾和底图复用。
- 引导和关卡用[首局与小关](../../../frameworks/qxqy-ui/templates/first-minute.md)。`lesson.lua` 按玩法回执撤提示，入账跟随实际到达。`choice.lua` 验证两种操作换局面后收益反转。弹窗、出手、跨关分别取时，父节点随锚点移动，重试直达原局。
- 查层序、复现、替身边界、真机分叉看 [§7–8.9](references/simulator-checks.md)。
- 做多画布、底图、复用判据、框架同步看 [§8.10–9](references/layout-contracts.md)。先跑 `node frameworks/qxqy-ui/tooling/check-shared.mjs` 和 `lua53 frameworks/qxqy-ui/tests/run_all.lua`。

## 0. 什么时候用这套框架（三问）

1. **界面上有"同一类东西重复很多个"**（棋盘格、列表行、卡片）→ 用。声明式 + diff 天然省掉几百行样板。
2. **界面有浮层/多屏切换**（帮助、结算、档案页）→ 用。`scenes` 栈 + 覆盖屏隔离能消掉"退出浮层后底层没回来"这一类 bug。
3. **只要几个静态控件、几乎不变** → 不必用，直接建控件更省事。

## 1. 四层与单向依赖（改代码前先定位自己在哪一层）

| 层 | 模块 | 只允许做的事 | 判据 |
|---|---|---|---|
| 平台 | `platform` | 碰 `game.*` / `ctl:*` / `Enum` | **除它以外任何模块出现 `game.`/`Enum.`/`ctl:` 都算违规** |
| 逻辑 | 项目自己的 `core_*` | 纯函数、无控件、无引擎 | 能 `lua5.3` 直接跑单测 |
| 视图 | `view_*` | `state → node 数组` | 不 print、不 require、零全局 |
| 协调 | `render` / `scenes` / `app` | 只做编排 | 不含业务判断 |

**排查顺序永远是：逻辑层→视图层→协调层→平台层。** 跨层推断（"代码看着对所以画面应该对"）是本项目最贵的错误来源。

## 2. 写一个屏的五步

```lua
-- 1) 模块骨架（注入依赖，不 require）
local M = {}
M.new = function(spec)
  local L, KIT = spec.layers, spec.kit
  local S = {}
  -- 2) 纯函数：state → node 数组
  function S.screen(opts)
    local nodes = {}
    nodes[#nodes+1] = { key='bg', layer='bg', tpl='cell', name='bg',
      pos={0,0}, size={opts.canvas[1]+60, opts.canvas[2]+60}, color=0xFFF7FAFF }
    -- 3) 形状/文字一律走 view_kit（胶囊=3 块，rrect=2 矩形+4 角圆）
    return nodes
  end
  return S
end
return M
```

4) **断言（headless，0.01s）**：
```lua
local issues = V.lint(nodes)            -- 期望 0
assert(#issues == 0, issues[1] and issues[1].msg)
-- 引擎侧：真跑 render + mock，读控件字段（不是读描述）
local R = RENDER.new{ platform = P } ; R.apply(nodes)
assert(R.get('hitR').imageId == 100002) -- 端点必须是圆
```
5) **接线**：`R.apply(V.screen{...})`；覆盖屏用独立 render 实例 + 先 clear。

## 3. 语义层号（层序不再靠"谁先建"）

```
wash 10 → bg 20 → plate 25 → board 30 → frame 35 → hud 40
        → panel 50 → card 60 → touch 70 → modal 80 → debug 99
```
`L.order('拼错的名字')` **抛错**（故意的：拼错层名等于随机层序）。

**引擎事实：没有可靠的 z 重排**（`SetAsLastSibling` 在模拟器是空操作）。已经建好的节点要"沉到别人下面"，唯一正确做法是重建整棵树；`render` 检测到这种需求会记 `R1` issue 而不是假装成功。

## 5. 三条硬约束

1. **覆盖屏必须用独立 render 实例。** 基础层每帧增量更新同一张 key 表；覆盖屏整屏重建。共用一张表 ⇒ 覆盖屏 apply 把基础层当"不在列表里"销毁 ⇒ 表现是"开浮层时棋盘偶尔整片消失"。
2. **open 覆盖屏先 `clear()` 再 `apply()`。** 分配前检查全平台在场数。430 是旧配置和回归夹具预算。
3. **服务端 textbox 恒在运行时实例之下。** 想让文字吃语义层号必须换成运行时实例；在那之前别把它塞进 `render.apply`（会和棋盘抢 key 表）。

## 6. 验证台阶（缺一层就会"以为好了"）

| 台阶 | 命令 | 成本 | 证明什么 | 不证明什么 |
|---|---|---|---|---|
| L0 | `lua5.3 tests/run_all.lua` | 0.01s | 结构/层序/几何/lint | 引擎真实行为 |
| L0.5 | 假引擎跑真用例（`engine_shim` + `run_cases`） | 7.8s / 70 例 | 日志与控件断言按真实语义求值 | 渲染、字体、音频时长 |
| L1 | 模拟器 runner | 分钟级 | 客户端仿真行为 | 真机与服务端图 |
| L2 | 出图人眼 | 秒级×屏数 | 字是否被裁、配色、圆角 | 交互（点击/悬停） |
| L2.5 | 与同版本 oracle 帧差分（语义匹配） | 秒级 | 每屏文本/几何/层序净差 | 观感好坏 |
| L3 | 真机日志（见 device-playtest-loop） | 分钟级 | 宿主真执行、字号/模板/键位错误 | 画面像素 |

**必知**：项目里往往有一半用例**没有任何控件断言**——它们全绿也不证明画面对。
- **参照版本门**：参照帧/图必须带 build tag+模块指纹且与被测同构建；旧帧当真值会把版本漂移记成实现 bug。
- **保存存活门**：写图类交付前让编辑器保存一次再回读（root/registryEntries/mounts host=活跃实例节点/模板 id/图挂载）；1838 三存后 9/12、mounts=0。
- **字号超限门**：真机日志 `字号超出限制`=0；模拟器 fits/textWidth 不作真机判据。
