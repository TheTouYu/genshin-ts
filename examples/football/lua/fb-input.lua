--[[==========================================================================
fb-input.lua v4 —— 真实足球 v3 · 客户端训练仪表板（HUD + 按键 + 力输入套件）
职责四件：
  ①HUD 排版：11 个 client-textbox 的字号/颜色/对齐/文案全部在运行时设
    （.gil 只管控件存在与初始位置尺寸；client-textbox 的文案/字号 CLI 改不了）
  ②本地计时：hud_timer 从 OnStart 起累计，按秒刷新
  ③按键 → 服务器信号 fb_input(key:int, state:int)，同时点亮横幅与状态行
  ④力输入套件（2026-11-17，design/FORCE-KIT-DESIGN.md）：fk_* 面板渲染 +
    23 个 cursor 热区（含 6 个叠在 hud_k1..k6 上的踢球热区=按键按钮化）→ fb_input；
    FK 本地镜像与服务端 zz-force-kit.ts 双端同 clamp（aimPanel 漂移教训）
【数据边界】比分只保留 setScore(a,b) 外部入口，服务端计分通道尚未接线；不轮询不存在的变量。
【真机事实】AddKeyEventListener 收 Enum.KeyEventType 枚举；Lua 无 try/catch，
  一句抛错整段中断 ⇒ 全部 pcall + 带名日志；写文本 = 字段赋值 c.text（无 SetText）；
  字号/颜色/对齐同为字段赋值（真机形态见 workspace/hmlt-qixia 霜华纪，已跑通）。
【文字判据】框高 ≥ 字号×1.45+4；v4 几何真源 UI.plan，设计与验证见 design/HUD-v4.md。
==========================================================================]]

local SIGNAL = 'fb_input'
local ROUTE = { seat = nil, seeded = false, request = 0, pending = nil, retry = 0 }

-- ARGB 整数色（真机形态：a*16777216 + r*65536 + g*256 + b）
local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local COL = {
  gold  = C(255, 232, 200, 138),  -- 标题描金
  white = C(255, 255, 253, 248),  -- 比分主字
  gray  = C(255, 185, 195, 212),  -- 计时/状态弱字
  skill = C(255, 226, 233, 244),  -- 技能条常规
  hot   = C(255, 127, 207, 106),  -- 横幅/触发强调（草绿）
  warm  = C(255, 255, 200, 120)   -- 进球提示
}

-- id=发给服务端的 keyId；names=候选枚举名（按序试）；line=HUD 文案
-- 每个动作绑两种物理键：**动作键（左键/E/空格/右键/F/X）+ 数字键 1~6**
-- 2026-10-29 真机实证：只绑动作键时「按 1~6 完全没反应」（用户按的是数字键）；两种都绑最稳
-- 2026-10-31 用户口径：**只认数字键 1-6**。
-- 之前每题还挂了游戏具名键作别名（左键/E/空格/右键/F/X），其中 E 与角色技能同键 ⇒
-- 把用户在编辑器里配的角色技能触发抢掉了（真机实测：按 E 只踢球、技能不施放）。别名全部移除。
local KEYS = {
  { id = 1, names = { 'KeyboardCraftspersonKey1Down' }, line = '① 推射 / 抢断  · 1' },
  { id = 2, names = { 'KeyboardCraftspersonKey2Down' }, line = '② 抽射 / 解围  · 2' },
  { id = 3, names = { 'KeyboardCraftspersonKey3Down' }, line = '③ 吊射 / 停球  · 3' },
  { id = 4, names = { 'KeyboardCraftspersonKey4Down' }, line = '④ 短传（地滚）· 4' },
  { id = 5, names = { 'KeyboardCraftspersonKey5Down' }, line = '⑤ 弧线球  · 5' },
  { id = 6, names = { 'KeyboardCraftspersonKey6Down' }, line = '⑥ 球放回正前  · 6' },
  -- 力输入套件（v3，design/FORCE-KIT-DESIGN.md；服务端 _GSTS_forceKit）
  { id = 7, names = { 'KeyboardCraftspersonKey7Down' }, line = '⑦ 施力（力套件）· 7' },
  { id = 8, names = { 'KeyboardCraftspersonKey8Down' }, line = '⑧ 清力（急停）· 8' },
  { id = 9, names = { 'KeyboardCraftspersonKey9Down' }, line = '⑨ 套件复位 · 9' },
  -- —— 调参面板（2026-10-31 用户口径）：点一次永久累加，之后每脚踢球都按「朝向×力度 + 右偏/上偏」 ——
  { id = 23, names = { 'KeyboardCraftspersonKey23Down' }, line = '⚙ 力度 +5%   · F5',  panel = 'pow', m = 1.05 },
  { id = 24, names = { 'KeyboardCraftspersonKey24Down' }, line = '⚙ 力度 −5%   · F6',  panel = 'pow', m = 1 / 1.05 },
  { id = 25, names = { 'KeyboardCraftspersonKey25Down' }, line = '⚙ 角度 +5°   · F7',  panel = 'ang', d = 5 },
  { id = 26, names = { 'KeyboardCraftspersonKey26Down' }, line = '⚙ 角度 −5°   · F8',  panel = 'ang', d = -5 },
  { id = 27, names = { 'KeyboardCraftspersonKey27Down' }, line = '⚙ 上偏 +1    · F9',  panel = 'up',  d = 1.0 },
  { id = 28, names = { 'KeyboardCraftspersonKey28Down' }, line = '⚙ 上偏 −1    · F10', panel = 'up',  d = -1.0 },
  { id = 10, names = { 'KeyboardCraftspersonKey10Down' }, line = '⚙ 复位 1.0/0/0 · 0',  panel = 'reset' }
}

-- 控件名 → 字号/颜色（文案在 setStatic / 事件里写）
local STYLE = {
  title = { name = 'hud_title', fs = 24, color = COL.gold },
  score = { name = 'hud_score', fs = 46, color = COL.white },
  timer = { name = 'hud_timer', fs = 22, color = COL.gray },
  toast = { name = 'hud_toast', fs = 40, color = COL.hot },
  state = { name = 'hud_state', fs = 24, color = COL.gray },
  k1 = { name = 'hud_k1', fs = 20, color = COL.skill },
  k2 = { name = 'hud_k2', fs = 20, color = COL.skill },
  k3 = { name = 'hud_k3', fs = 20, color = COL.skill },
  k4 = { name = 'hud_k4', fs = 20, color = COL.skill },
  k5 = { name = 'hud_k5', fs = 20, color = COL.skill },
  k6 = { name = 'hud_k6', fs = 20, color = COL.skill }
}

local SLOTS = { 'k1', 'k2', 'k3', 'k4', 'k5', 'k6' }

local ref = {}          -- 控件名 → 控件对象
local missing = {}      -- 取不到的控件名（只报一次）
local G = {
  t = 0,                -- 本局累计秒（OnUpdate 累加）
  sec = -1,             -- 上次刷新的整秒
  toastT = 0,           -- 横幅剩余秒
  stateT = 0,           -- 底边操作提示剩余秒；常态不常驻
  scoreA = 0,
  scoreB = 0,
  lastLine = '',
  globals = 0
}

local function log(msg) print('[fb-in] ' .. tostring(msg)) end

local function send(keyId, state)
  local ok, err = pcall(function()
    if keyId > 0 then
      local pid = ROUTE.seat
      if pid ~= 1 and pid ~= 2 then error('player seat not ready') end
      state = pid
    end
    local sig = game.ServerSignal(SIGNAL)
    if sig == nil then error('game.ServerSignal(' .. SIGNAL .. ') returned nil') end
    sig:AddInt(keyId)
    sig:AddInt(state)
    sig:SendSignal()
  end)
  if not ok then log('pcall fail err send ' .. tostring(err)) end
  return ok
end

-- 宿主 = 容器节点；子控件直接挂在它下面（真机跑通形态）
local function host()
  local ok, obj = pcall(function() return script.object end)
  if not ok or obj == nil then return nil end
  return obj
end

local function getCtl(name)
  if ref[name] ~= nil then return ref[name] end
  local h = host()
  if h == nil then
    if not missing[name] then log('err host nil ' .. name); missing[name] = true end
    return nil
  end
  local ok, child = pcall(function() return h:GetChild(name) end)
  if ok and child ~= nil then ref[name] = child; return child end
  if not missing[name] then log('hud-miss ' .. name); missing[name] = true end
  return nil
end

local function setText(name, value)
  local c = getCtl(name)
  if c == nil then return end
  local ok, err = pcall(function() c.text = value end)
  if not ok then log('pcall fail text ' .. name .. ' ' .. tostring(err)) end
end

local function setColor(name, color)
  local c = getCtl(name)
  if c == nil then return end
  local ok, err = pcall(function() c.fontColor = color end)
  if not ok then log('pcall fail color ' .. name .. ' ' .. tostring(err)) end
end

local function setStyle(name, fs, color)
  local c = getCtl(name)
  if c == nil then return end
  -- 每条属性单独 pcall：一条失败不挡其余（真机属性名/类型按版本有差异）
  if fs ~= nil then
    local ok, err = pcall(function() c.fontSize = math.max(1, math.floor(fs + 0.5)) end)
    if not ok then log('pcall fail fontSize ' .. name .. ' ' .. tostring(err)) end
  end
  if color ~= nil then
    local ok, err = pcall(function() c.fontColor = color end)
    if not ok then log('pcall fail fontColor ' .. name .. ' ' .. tostring(err)) end
  end
  -- 对齐：真机**只收枚举**（2026-10-29 真机日志实证，字段 f23：
  --   `bad argument #2 to 'horizontalAlignment' (TextHorizontalAlignment expected, got string)`）；
  -- 模拟器（fengari）收字符串 ⇒ 先取枚举，取不到再回落字符串，两边都能跑。
  local hAlign = nil
  local vAlign = nil
  pcall(function() hAlign = Enum.TextHorizontalAlignment.Middle end)
  pcall(function() vAlign = Enum.TextVerticalAlignment.Middle end)
  local okh, errh = pcall(function() c.horizontalAlignment = hAlign or 'Middle' end)
  if not okh then log('pcall fail alignH ' .. name .. ' ' .. tostring(errh)) end
  local okv, errv = pcall(function() c.verticalAlignment = vAlign or 'Middle' end)
  if not okv then log('pcall fail alignV ' .. name .. ' ' .. tostring(errv)) end
end

local function two(n)
  if n < 10 then return '0' .. tostring(n) end
  return tostring(n)
end

local function fmtClock(sec)
  local s = math.floor(sec)
  return two(math.floor(s / 60)) .. ':' .. two(s % 60)
end

local function renderScore()
  setText(STYLE.score.name, tostring(G.scoreA) .. ' : ' .. tostring(G.scoreB))
end

local function renderTimer()
  setText(STYLE.timer.name, fmtClock(G.t))
end

-- 横幅：显示 text 共 dur 秒；空串 = 隐藏（不依赖 SetVisible，真机该 API 不可靠）
local function showToast(text, dur, color)
  setText(STYLE.toast.name, text or '')
  G.toastT = dur or 1.2
  if color ~= nil then setColor(STYLE.toast.name, color) end
end

-- 对外：setScore(a, b) 由进球事件调用；也可被后续通道直接调
function setScore(a, b)
  G.scoreA = math.floor(tonumber(a) or 0)
  G.scoreB = math.floor(tonumber(b) or 0)
  renderScore()
  showToast('进球！' .. tostring(G.scoreA) .. ' : ' .. tostring(G.scoreB), 2.5, COL.warm)
end

local function setState(line)
  G.lastLine = line
  G.stateT = 1.6
  setText(STYLE.state.name, line)
end

-- 比分通道（未接线，标死）：服务端进球事件还没接到 HUD。
-- 现只保留 setScore(a,b) 作为对外接口，等通道接上再调用；轮询全局变量的旧实现已删除（无消费者）。
-- setStatic/applyStyles 定义已移到 FK 块之后（FKSTYLE/FKZONES 必须先于其词法位置，pairs(nil) 教训）

-- —— 面板本地镜像（服务端 _GSTS_aimPanel 同步做同一组运算，clamp 边界逐字对齐 ⇒ 不漂）——
-- S6（2026-11-02）：力度=百分比步进（×1.05 / ÷1.05，clamp [0.2,2.2]），右偏 m/s 改角度 ±5°（±75）。
-- ⚠️ clamp 必须与 zz-aim-panel.ts 的 POW_MIN/POW_MAX/ANG_MAX/OFF_LIM 完全一致，漂移教训见上。
local PANEL = { pow = 1.0, ang = 0, up = 0 }
local function panelText()
  return string.format('踢球 %d%% · 偏角 %+d° · 上偏 %+d', math.floor(PANEL.pow * 100 + 0.5), PANEL.ang, PANEL.up)
end
local function panelApply(entry)
  if entry.panel == 'reset' then
    PANEL.pow, PANEL.ang, PANEL.up = 1.0, 0, 0
  elseif entry.panel == 'pow' then
    PANEL.pow = PANEL.pow * entry.m
    if PANEL.pow < 0.2 then PANEL.pow = 0.2 end
    if PANEL.pow > 2.2 then PANEL.pow = 2.2 end
  elseif entry.panel == 'ang' then
    PANEL.ang = PANEL.ang + entry.d
    if PANEL.ang > 75 then PANEL.ang = 75 end
    if PANEL.ang < -75 then PANEL.ang = -75 end
  elseif entry.panel == 'up' then
    PANEL.up = PANEL.up + entry.d
    if PANEL.up > 8 then PANEL.up = 8 end
    if PANEL.up < -8 then PANEL.up = -8 end
  end
  setState(panelText())
end

-- —— 力输入套件（v3，design/FORCE-KIT-DESIGN.md §3/§5）——
-- .gil 控件名对照：文本框 fk_* / 热区 fk_az_*（± 步进/预设/动作）+ fk_kick1..6（叠 hud_k1..k6）
-- ⚠️ FK 镜像 clamp 必须与 zz-force-kit.ts 的 XYZ_LIM(±100)/S_MIN(0.1)/S_MAX(10) 逐字一致
local FKSTYLE = {
  title  = { name = 'fk_title',  fs = 22, color = COL.gold },
  status = { name = 'fk_status', fs = 18, color = COL.gray },
  vx = { name = 'fk_vx', fs = 20, color = COL.skill },
  vy = { name = 'fk_vy', fs = 20, color = COL.skill },
  vz = { name = 'fk_vz', fs = 20, color = COL.skill },
  vs = { name = 'fk_vs', fs = 20, color = COL.skill },
  xm = { name = 'fk_xm', fs = 20, color = COL.skill }, xp = { name = 'fk_xp', fs = 20, color = COL.skill },
  ym = { name = 'fk_ym', fs = 20, color = COL.skill }, yp = { name = 'fk_yp', fs = 20, color = COL.skill },
  zm = { name = 'fk_zm', fs = 20, color = COL.skill }, zp = { name = 'fk_zp', fs = 20, color = COL.skill },
  sm = { name = 'fk_sm', fs = 20, color = COL.skill }, sp = { name = 'fk_sp', fs = 20, color = COL.skill },
  p1 = { name = 'fk_p1', fs = 20, color = COL.skill }, p2 = { name = 'fk_p2', fs = 20, color = COL.skill },
  p3 = { name = 'fk_p3', fs = 20, color = COL.skill }, p4 = { name = 'fk_p4', fs = 20, color = COL.skill },
  p5 = { name = 'fk_p5', fs = 20, color = COL.skill },
  apply = { name = 'fk_apply', fs = 20, color = COL.gold },
  clear = { name = 'fk_clear', fs = 20, color = COL.skill },
  reset = { name = 'fk_reset', fs = 20, color = COL.skill },
  step  = { name = 'fk_step',  fs = 18, color = COL.skill }
}

-- FK 本地镜像（服务端 zz-force-kit.ts 持有真值，这里只做显示与即时反馈）
local FK = { x = 1.0, y = 0.0, z = 0.0, s = 1.0, step = 1 }  -- step: 0=×0.1 1=×1 2=×10
local FK_STEPS = { 0.1, 1, 10 }
local FK_PRESETS = {
  { 1.0, 0.0, 0.0, 1.0, '推射' },
  { 1.0, 0.5, 0.0, 1.6, '抽射' },
  { 0.5, 1.2, 0.0, 1.0, '吊射' },
  { 1.0, 0.1, 0.0, 1.2, '短传' },
  { 1.0, 0.25, 0.7, 1.4, '弧线' }
}
local FK_AXIS = { x = 'x 前后', y = 'y 上下', z = 'z 左右', s = 's 缩放' }

local function fkClamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

local function fkNumber(v, signed)
  if math.abs(v) < 0.005 then v = 0 end
  local s = string.format('%.2f', v):gsub('0+$', ''):gsub('%.$', '')
  if signed and v >= 0 then s = '+' .. s end
  return s
end

local function fkRender()
  setText(FKSTYLE.vx.name, fkNumber(FK.x, true))
  setText(FKSTYLE.vy.name, fkNumber(FK.y, true))
  setText(FKSTYLE.vz.name, fkNumber(FK.z, true))
  setText(FKSTYLE.vs.name, '×' .. fkNumber(FK.s))
  setText(FKSTYLE.step.name, '步进×' .. tostring(FK_STEPS[FK.step + 1]))
end

local function fkStatus(msg)
  setText(FKSTYLE.status.name, msg)
end

local function signalValue(params, index)
  local value = params and params[index]
  if type(value) == 'table' then value = value.value or value.intValue or value.floatValue end
  return tonumber(value)
end

local function transmitForce(p)
  local ok, err = pcall(function()
    local sig = game.ServerSignal('fb_force')
    sig:AddInt(p.seat)
    sig:AddFloat(p.x); sig:AddFloat(p.y); sig:AddFloat(p.z); sig:AddFloat(p.s)
    sig:AddInt(p.request)
    sig:SendSignal()
  end)
  if not ok then log('force send failed ' .. tostring(err)) end
  return ok
end

local function requestForce()
  if not ROUTE.seat or not ROUTE.seeded then fkStatus('正在分配玩家席位，请稍候'); return false end
  if ROUTE.pending then fkStatus('上一组施力等待服务器确认'); return false end
  ROUTE.request = ROUTE.request + 1
  local p = { seat = ROUTE.seat, request = ROUTE.request, x = FK.x, y = FK.y, z = FK.z, s = FK.s, age = 0, tries = 1 }
  ROUTE.pending = p
  if not transmitForce(p) then ROUTE.pending = nil; fkStatus('施力消息发送失败，请重试'); return false end
  log(string.format('force request=%d seat=%d tuple=(%.3f,%.3f,%.3f,%.3f)', p.request, p.seat, p.x, p.y, p.z, p.s))
  return true
end

local function registerReplies()
  script:RegisterServerSignalHandler(SIGNAL, function(_, params)
    local key, state = signalValue(params, 1), signalValue(params, 2)
    if key == -100 and (state == 1 or state == 2) then
      if ROUTE.seat ~= state then
        ROUTE.seat = state
        log('seat assigned ' .. tostring(state))
        send(-100, state)
      end
    elseif (key == -101 or key == -102) and ROUTE.pending and state == ROUTE.pending.request then
      ROUTE.pending = nil
      log('force reply=' .. tostring(key) .. ' request=' .. tostring(state))
      fkStatus(key == -101 and '服务器已接收本组施力' or '施力未执行：角色未就绪或球距过近，请移动后重试')
    end
  end)
  script:RegisterServerSignalHandler('fb_force', function(_, params)
    local seat, request = signalValue(params, 1), signalValue(params, 6) or 0
    if seat == 1 or seat == 2 then
      ROUTE.request = math.max(ROUTE.request, request)
      ROUTE.seeded = true
    end
  end)
end

-- 按键语义（与 zz-force-kit.ts multipleBranches 同表）：先更新本地镜像再发信号
local function fkFire(key)
  if key == 7 then
    if not requestForce() then return end
  elseif not send(key, 1) then fkStatus('正在分配玩家席位，请稍候'); return end
  if key >= 31 and key <= 38 then
    local axis = (key <= 32) and 'x' or ((key <= 34) and 'y' or ((key <= 36) and 'z' or 's'))
    local sign = (key % 2 == 0) and 1 or -1  -- 偶数键=+，奇数键=−
    local lo, hi = -100, 100
    if axis == 's' then lo, hi = 0.1, 10 end
    FK[axis] = fkClamp(FK[axis] + FK_STEPS[FK.step + 1] * sign, lo, hi)
    fkStatus(FK_AXIS[axis] .. ' ' .. fkNumber(FK[axis], true) .. '（步进×' .. tostring(FK_STEPS[FK.step + 1]) .. '）')
  elseif key == 39 then
    FK.step = (FK.step + 1) % 3
    fkStatus('步进 → ×' .. tostring(FK_STEPS[FK.step + 1]))
  elseif key >= 41 and key <= 45 then
    local p = FK_PRESETS[key - 40]
    FK.x, FK.y, FK.z, FK.s = p[1], p[2], p[3], p[4]
    fkStatus(string.format('预设 %s (%.2f, %.2f, %.2f, s=%.1f)', p[5], p[1], p[2], p[3], p[4]))
  elseif key == 9 then
    FK.x, FK.y, FK.z, FK.s, FK.step = 1.0, 0.0, 0.0, 1.0, 1
    fkStatus('套件复位 (1, 0, 0, s=1)')
  elseif key == 7 then
    fkStatus('力 (' .. fkNumber(FK.x, true) .. ', ' .. fkNumber(FK.y, true) .. ', ' .. fkNumber(FK.z, true) .. ') ×' .. fkNumber(FK.s))
  elseif key == 8 then
    fkStatus('已请求清除自由力')
  end
  fkRender()
end

-- 热区接线：动作挂 CursorClick（Down 会连发，tetris 结算键教训）；
-- 枚举先行 string 兜底（AddKeyEventListener 同款真机纪律 D561）
local function armZone(zoneName, fn)
  local c = getCtl(zoneName)
  if c == nil then return false end
  local ok, err = pcall(function()
    pcall(function() c.raycastTarget = true end)
    local ev = nil
    pcall(function() ev = Enum.CursorEventType.CursorClick end)
    if ev ~= nil then
      c:AddCursorEventListener(ev, function() fn() end)
    else
      c:AddCursorEventListener('CursorClick', function() fn() end)
    end
  end)
  if ok then
    log('zone ' .. zoneName .. ' armed')
  else
    log('zone fail ' .. zoneName .. ' ' .. tostring(err))
  end
  return ok
end

-- 热区表：t=视觉文本框名（setStatic 用），z=热区名，k=fb_input 键
local FKZONES = {
  { t = 'fk_xm', z = 'fk_az_xm', k = 31 }, { t = 'fk_xp', z = 'fk_az_xp', k = 32 },
  { t = 'fk_ym', z = 'fk_az_ym', k = 33 }, { t = 'fk_yp', z = 'fk_az_yp', k = 34 },
  { t = 'fk_zm', z = 'fk_az_zm', k = 35 }, { t = 'fk_zp', z = 'fk_az_zp', k = 36 },
  { t = 'fk_sm', z = 'fk_az_sm', k = 37 }, { t = 'fk_sp', z = 'fk_az_sp', k = 38 },
  { t = 'fk_p1', z = 'fk_az_p1', k = 41 }, { t = 'fk_p2', z = 'fk_az_p2', k = 42 },
  { t = 'fk_p3', z = 'fk_az_p3', k = 43 }, { t = 'fk_p4', z = 'fk_az_p4', k = 44 },
  { t = 'fk_p5', z = 'fk_az_p5', k = 45 },
  { t = 'fk_apply', z = 'fk_az_apply', k = 7 },
  { t = 'fk_clear', z = 'fk_az_clear', k = 8 },
  { t = 'fk_reset', z = 'fk_az_reset', k = 9 },
  { t = 'fk_step', z = 'fk_az_step', k = 39 }
}

local function setStatic()
  setText(STYLE.title.name, '⚽ 千星足球 · 技能演练')
  for i, slot in ipairs(SLOTS) do
    setText(STYLE[slot].name, KEYS[i].line)
  end
  -- 力套件静态文案（数值行/步进由 fkRender 刷）
  local FKBTN_TEXT = {
    fk_xm = '−', fk_xp = '+', fk_ym = '−', fk_yp = '+',
    fk_zm = '−', fk_zp = '+', fk_sm = '−', fk_sp = '+',
    fk_p1 = '推射', fk_p2 = '抽射', fk_p3 = '吊射', fk_p4 = '短传', fk_p5 = '弧线',
    fk_apply = '施力 7', fk_clear = '清力 8', fk_reset = '复位 9'
  }
  setText(FKSTYLE.title.name, '力输入试验台 · 7=施力')
  for _, b in ipairs(FKZONES) do
    setText(b.t, FKBTN_TEXT[b.t] or '')
  end
  renderScore()
  renderTimer()
  setText(STYLE.toast.name, '')
  setState('技能演练 · 按 ①~⑥ 触发 · 左侧力试验台')
end

local function applyStyles()
  for _, s in pairs(STYLE) do setStyle(s.name, s.fs, s.color) end
  for _, s in pairs(FKSTYLE) do setStyle(s.name, s.fs, s.color) end
end

-- 统一开火：键盘 handler 与踢球热区共用（同一条日志/横幅/状态行路径）
local function fireEntry(entry)
  log('key ' .. tostring(entry.id))
  if entry.id >= 7 and entry.id <= 9 then
    fkFire(entry.id)
    setState(entry.line)
    return
  end
  if not send(entry.id, 1) then setState('正在分配玩家席位，请稍候'); return end
  if entry.panel ~= nil then
    panelApply(entry)
  else
    setState(entry.line .. ' · 已触发')
  end
end

local function fireKey(i)
  local entry = KEYS[i]
  if entry ~= nil then fireEntry(entry) end
end

local function armForceKit()
  local armed = 0
  for _, b in ipairs(FKZONES) do
    if armZone(b.z, function()
      fkFire(b.k)
    end) then armed = armed + 1 end
  end
  -- 踢球热区：叠在 hud_k1..k6 上（按键 1-6 按钮化，移动端可用）
  for i = 1, 6 do
    local idx = i
    if armZone(string.format('fk_kick%d', idx), function() fireKey(idx) end) then armed = armed + 1 end
  end
  return armed
end

local function makeHandler(entry)
  return function()
    fireEntry(entry)
    return true
  end
end

local function listen(entry)
  local handler = makeHandler(entry)
  local h = host()
  if h == nil then
    log('err host ' .. tostring(h) .. ' (key ' .. tostring(entry.id) .. ')')
    return false
  end
  local bound = 0
  for _, enumName in ipairs(entry.names) do
    local ok, err = pcall(function()
      local ev = Enum.KeyEventType[enumName]
      if ev == nil then error('Enum.KeyEventType.' .. enumName .. ' is nil') end
      h:AddKeyEventListener(ev, handler)
    end)
    if ok then
      bound = bound + 1
      log('listen ' .. enumName .. ' via enum')
    else
      local ok2 = pcall(function() h:AddKeyEventListener(enumName, handler) end)
      if ok2 then
        bound = bound + 1
        log('listen ' .. enumName .. ' via string')
      else
        log('miss ' .. enumName .. ' enum=' .. tostring(err))
      end
    end
  end
  if bound == 0 then log('err listen key ' .. tostring(entry.id) .. ' (all names failed)') end
  return bound > 0
end

function OnInit()
end

-- HUD 控件命中数（0..34 = STYLE 11 + FKSTYLE 23）：心跳自检用
local function countHud()
  local n = 0
  for _, s in pairs(STYLE) do if getCtl(s.name) ~= nil then n = n + 1 end end
  for _, s in pairs(FKSTYLE) do if getCtl(s.name) ~= nil then n = n + 1 end end
  return n
end

-- v4 训练仪表板：复用本图的 textbox/cursor，底板从具名 image 模板实例化。
-- 控件不挂自定义字段；几何只存于 UI.plan，折叠/分辨率变化共用同一写入口。
local UI = { plan = {}, dynamic = {}, buttons = {}, w = 1600, h = 900, s = 1, folded = true, poll = 0 }
local THEME = {
  plate = C(255, 30, 45, 44), row = C(255, 37, 54, 52), button = C(255, 49, 67, 63),
  hover = C(255, 68, 91, 80), down = C(255, 25, 41, 37), white = C(255, 232, 236, 220),
  gray = C(255, 161, 179, 167), gold = C(255, 211, 186, 126), main = C(255, 164, 191, 140),
  ink = C(255, 31, 49, 36)
}
local function uiCall(c, method, a, b)
  if not c then return false end
  local ok, err
  if b ~= nil then ok, err = pcall(function() c[method](c, a, b) end)
  elseif a ~= nil then ok, err = pcall(function() c[method](c, a) end)
  else ok, err = pcall(function() c[method](c) end) end
  if not ok then log('layout fail ' .. method .. ' ' .. tostring(err)) end
  return ok
end
local function uiSet(c, field, value)
  if not c then return false end
  local ok, err = pcall(function() c[field] = value end)
  if not ok then log('layout fail ' .. field .. ' ' .. tostring(err)) end
  return ok
end
local function uiInstance(source, name)
  if ref[name] then return ref[name] end
  -- Layout children are not runtime templates. These controls are now packaged
  -- as named children in the map and checked against the real asset inventory.
  local c = getCtl(name)
  if not c then UI.problem = name; log('layout fail missing child ' .. name); return nil end
  ref[name] = c; UI.dynamic[#UI.dynamic + 1] = { c = c, name = name }
  return c
end
local function uiNode(c, name, x, y, w, h, force)
  local n = { c = c, name = name, x = x, y = y, w = w, h = h, force = force }
  if name:find('hud_k', 1, true) or name:find('fk_kick', 1, true) or name == '_plate_keys' or name == '_keys_title' or name == '_kick_tuning' then n.dock = 'rm'
  elseif name == 'hud_state' or name == '_plate_status' then n.dock = 'cb'
  elseif name == '_plate_score' or name == 'hud_title' or name == 'hud_score' or name == 'hud_timer' or name == 'hud_toast' then n.dock = 'ct' end
  UI.plan[#UI.plan + 1] = n
  return n
end
local function uiPlace(n, dy)
  local s, hidden = UI.s, UI.folded and n.force
  local x, y = n.x, n.y
  local dw, dh = UI.w / s - UI.baseW, UI.h / s - UI.baseH
  if n.dock == 'rm' then x, y = x + dw, y + dh * 0.46
  elseif n.dock == 'cb' then x, y = x + dw / 2, y + dh
  elseif n.dock == 'ct' then x = x + dw / 2 end
  local width, height, font = n.w * s, n.h * s, n.fs and n.fs * s
  if UI.h < 540 then
    local action = tonumber(n.name:match('hud_k(%d)$') or n.name:match('fk_kick(%d)$'))
    if action then
      -- Touch targets keep their physical size; scaling the PC HUD alone made
      -- these only 16px high on a landscape phone.
      local col, row = (action - 1) % 2, math.floor((action - 1) / 2)
      x, y = (UI.w - 12 - 110 + col * 76) / s, (UI.h * 0.46 + row * 48) / s
      width, height = n.fs and 66 or 72, 44
      if font then font = 12 end
    elseif n.force or n.name:find('_force_tab', 1, true) or n.name == '_fold' or n.name == '_fold_hit' then
      s = math.min(UI.w * 0.285 / 286, UI.h * 0.86 / 388)
      x, y = n.x, n.y - 154 + (UI.h - 388 * s) / (2 * s)
      width, height = n.w * s, n.h * s
      if n.fs then font = math.max(11, n.fs * s)
      elseif n.w <= 126 then width, height = math.max(32, width), math.max(32, height) end
    end
  end
  uiCall(n.c, 'SetAnchorMin', 0.5, 0.5); uiCall(n.c, 'SetAnchorMax', 0.5, 0.5)
  local pixelHeight = height
  if font then pixelHeight = math.max(pixelHeight, math.floor(font + 0.5) * 1.45 + 4) end
  uiCall(n.c, 'SetPivot', 0.5, 0.5); uiCall(n.c, 'SetSizeDelta', width, pixelHeight)
  -- 官方父中心坐标系，Y 向上；真机 10-30 已证 cursor 与视觉件的 y 同号。
  uiCall(n.c, 'SetAnchoredPosition', hidden and -10000 or (x * s - UI.w / 2), hidden and -10000 or (UI.h / 2 - (y + (dy or 0)) * s))
  if font then uiSet(n.c, 'fontSize', math.max(1, math.floor(font + 0.5))) end
end
local function uiRect(name, x, y, w, h, color, force, imageId)
  local c = uiInstance('hud_plate_template', name)
  local source; pcall(function() source = Enum.ImageSource.StaticReference end)
  uiCall(c, 'SetImage', source or 'StaticReference', imageId or 100001)
  uiSet(c, 'imageColor', color)
  local n = uiNode(c, name, x, y, w, h, force); n.image = true
  return n
end
local function uiText(name, value, x, y, w, h, fs, color, force, dynamic, left)
  local c = dynamic and uiInstance('hud_title', name) or getCtl(name)
  if value ~= nil then uiSet(c, 'text', value) end
  setStyle(name, fs * UI.s, color or THEME.white)
  if left then local a; pcall(function() a = Enum.TextHorizontalAlignment.Left end); uiSet(c, 'horizontalAlignment', a or 'Left') end
  local n = uiNode(c, name, x, y, w, math.max(h, fs * 1.45 + 6), force); n.fs = fs
  return n
end
local function uiEvent(c, eventName, fn)
  local e; pcall(function() e = Enum.CursorEventType[eventName] end)
  return uiCall(c, 'AddCursorEventListener', e or eventName, fn)
end
local function uiSound()
  -- 官方库：按钮点击_轻_卡通_03，0.151s，避免步进连点时长音拖尾。
  local ok, err = pcall(function() game.PlayAudio2D(50884) end)
  if not ok and not UI.audioFailed then UI.audioFailed = true; log('audio fail ' .. tostring(err)) end
end
local function uiButton(name, zone, label, x, y, w, h, force, primary, help)
  local normal = primary and THEME.main or THEME.button
  local bg = uiRect('_bg_' .. name, x, y, w, h, normal, force)
  local tx = uiText(name, label, x, y, w - 6, h, 14, primary and THEME.ink or THEME.white, force)
  local hit = uiNode(getCtl(zone), zone, x, y, w, h, force)
  local function style(state)
    local dy = state == 'hover' and -2 or (state == 'down' and 1 or 0)
    uiSet(bg.c, 'imageColor', state == 'hover' and THEME.hover or (state == 'down' and THEME.down or normal))
    uiPlace(bg, dy); uiPlace(tx, dy)
  end
  uiSet(hit.c, 'raycastTarget', true)
  -- 点击动作仍由 armForceKit 唯一注册；此处只注册交互反馈，不重复发送信号。
  uiEvent(hit.c, 'CursorEnter', function() style('hover'); if help then setState(help) end end)
  uiEvent(hit.c, 'CursorExit', function() style('normal') end)
  uiEvent(hit.c, 'CursorDown', function() style('down') end)
  uiEvent(hit.c, 'CursorUp', function() style('hover') end)
  uiEvent(hit.c, 'CursorClick', uiSound)
  UI.buttons[#UI.buttons + 1] = { bg = bg, text = tx, hit = hit, style = style }
  log('ctl ' .. zone .. ' px=' .. math.floor(x * UI.s) .. ' py=' .. math.floor(y * UI.s) .. ' w=' .. math.floor(w * UI.s) .. ' h=' .. math.floor(h * UI.s))
end
local function uiRelayout()
  for _, n in ipairs(UI.plan) do uiPlace(n) end
  for i = #UI.plan, 1, -1 do local n = UI.plan[i]; if n.image then uiCall(n.c, 'SetAsFirstSibling') end end
  for _, n in ipairs(UI.plan) do if not n.image then uiCall(n.c, 'SetAsLastSibling') end end
end
local function uiBuild(w, h)
  UI.w, UI.h, UI.s = w, h, math.min(w / 1280, h / 720, 1.25)
  local W, H = w / UI.s, h / UI.s
  UI.baseW, UI.baseH = W, H
  local L, T, KX, KY = 12, 154, W - 123, H * 0.46
  -- 只在初次构造；分辨率变化只重排 UI.plan，不重新实例化或重复注册事件。
  UI.plan, UI.buttons = {}, {}
  -- 3D 场景优先：常态仅短记分牌、左缘胶囊和贴右下六键，无大键区/底部底板。
  uiRect('_plate_score', W / 2, 27, 232, 42, THEME.plate)
  uiRect('_plate_force', L + 143, T + 194, 286, 388, THEME.plate, true)
  uiRect('_plate_force_head', L + 143, T + 22, 286, 44, THEME.row, true)
  uiRect('_force_tab_mid', L + 46, T + 22, 60, 32, THEME.button)
  uiRect('_force_tab_left', L + 16, T + 22, 32, 32, THEME.button, false, 100002)
  uiRect('_force_tab_right', L + 76, T + 22, 32, 32, THEME.button, false, 100002)
  uiText('hud_title', '训练场', W / 2 - 82, 27, 50, 24, 11, THEME.gray)
  uiText('hud_score', nil, W / 2 - 10, 27, 82, 36, 20, THEME.white)
  uiText('hud_timer', nil, W / 2 + 77, 27, 64, 28, 14, THEME.gold)
  uiText('hud_toast', nil, W / 2, 77, 460, 34, 17, THEME.gold)
  uiText('hud_state', '', W / 2, H - 18, 500, 28, 11, THEME.gray)
  G.lastLine, G.stateT = '', 0
  uiText('fk_title', '自由施力', L + 196, T + 22, 132, 28, 15, THEME.white, true)
  uiText('_force_help', '连线坐标 · 从玩家指向足球', L + 143, T + 62, 258, 26, 11, THEME.gray, true, true, true)
  local axes = { { 'x', 'X  前后' }, { 'y', 'Y  上下' }, { 'z', 'Z  侧向' }, { 's', 'S  倍率' } }
  for i, axis in ipairs(axes) do
    local y, a = T + 100 + (i - 1) * 40, axis[1]
    uiRect('_plate_row_' .. a, L + 143, y, 266, 36, THEME.row, true)
    uiText('_axis_' .. a, axis[2], L + 52, y, 80, 30, 12, THEME.gray, true, true, true)
    uiText('fk_v' .. a, nil, L + 135, y, 78, 32, 17, THEME.gold, true)
    uiButton('fk_' .. a .. 'm', 'fk_az_' .. a .. 'm', '−', L + 211, y, 32, 32, true)
    uiButton('fk_' .. a .. 'p', 'fk_az_' .. a .. 'p', '+', L + 251, y, 32, 32, true)
  end
  for i, p in ipairs(FK_PRESETS) do uiButton('fk_p' .. i, 'fk_az_p' .. i, i == 5 and '侧向' or p[5], L + 31 + (i - 1) * 55, T + 256, 49, 32, true) end
  uiButton('fk_apply', 'fk_az_apply', '7  施力', L + 57, T + 302, 88, 38, true, true)
  uiButton('fk_clear', 'fk_az_clear', '8  清力', L + 155, T + 302, 88, 38, true)
  uiButton('fk_reset', 'fk_az_reset', '9  复位', L + 245, T + 302, 72, 38, true)
  uiButton('fk_step', 'fk_az_step', nil, L + 77, T + 346, 126, 30, true)
  uiText('_force_limit', '力 ≠ 球速 · 上限22m/s', L + 215, T + 346, 138, 28, 10, THEME.gray, true, true)
  uiText('fk_status', '调整参数后按 7 施力', L + 143, T + 375, 258, 26, 11, THEME.gray, true, false, true)
  local labels = { '推射', '抽射', '吊射', '短传', '弧线', '放球' }
  for i = 1, 6 do uiButton('hud_k' .. i, 'fk_kick' .. i, i .. '  ' .. labels[i], KX - 57 + ((i - 1) % 2) * 116, KY + math.floor((i - 1) / 2) * 32, 110, 30, false, false, KEYS[i].line) end
  -- 折叠入口是地图预置子控件；布局实例不能当作可实例化模板。
  uiInstance('hud_title', '_fold')
  local foldHit = uiInstance('fk_az_step', '_fold_hit')
  uiText('_fold', UI.folded and '施力 ›' or '‹ 收起', L + 46, T + 22, 84, 28, 13, THEME.white)
  uiNode(foldHit, '_fold_hit', L + 46, T + 22, 92, 32)
  uiSet(foldHit, 'raycastTarget', true)
  if not UI.foldArmed and foldHit then
    UI.foldArmed = true
    uiEvent(foldHit, 'CursorClick', function()
      UI.folded = not UI.folded; setText('_fold', UI.folded and '施力 ›' or '‹ 收起'); uiRelayout(); uiSound()
    end)
  end
  uiCall(getCtl('hud_plate_template'), 'SetAnchoredPosition', -10000, -10000)
  fkRender(); uiRelayout()
  if UI.problem then fkStatus('界面资源未就绪：' .. UI.problem); setState('界面加载不完整 · 请重新加载地图并查脚本日志'); G.stateT = 5 end
  log('hud layout canvas=' .. math.floor(w) .. 'x' .. math.floor(h) .. ' nodes=' .. #UI.plan)
end
local function uiCanvas()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and type(w) == 'number' and type(h) == 'number' and w > 0 and h > 0 then return w, h end
  return 1600, 900
end

function OnStart()
  log('onstart v5.20261129.roster-snapshot')
  local repliesOk, repliesError = pcall(registerReplies)
  if not repliesOk then log('reply registration failed ' .. tostring(repliesError)) end
  applyStyles()
  setStatic()
  fkRender()
  fkStatus('x/y/z 连线系 · z 侧向 · s 倍率')
  uiSet(host(), 'showCursor', true)
  local w, h = uiCanvas()
  uiBuild(w, h)
  send(0, 100 + countHud())       -- 心跳 1：100+HUD 命中数（34 = 全部找到）
  local n = 0
  for _, k in ipairs(KEYS) do if listen(k) then n = n + 1 end end
  send(0, n)                      -- 心跳 2：成功注册的键数
  local z = armForceKit()
  send(0, 200 + z)                -- 心跳 3：200+热区接线数（23 = 全部就位）
  log('listen ok ' .. tostring(n) .. '/' .. tostring(#KEYS) .. ' zones ' .. tostring(z) .. '/23')
end

function OnUpdate(dt)
  local step = math.max(0, tonumber(dt) or 0)
  G.t = G.t + step
  if not ROUTE.seat or not ROUTE.seeded then
    ROUTE.retry = ROUTE.retry + step
    if ROUTE.retry >= 1 then ROUTE.retry = 0; send(0, 223) end
  end
  local p = ROUTE.pending
  if p then
    p.age = p.age + step
    if p.age >= 1 then
      p.age = 0
      if p.tries < 3 then p.tries = p.tries + 1; transmitForce(p)
      else ROUTE.pending = nil; fkStatus('未收到施力回执，请确认球的响应后再试'); log('force reply timeout request=' .. p.request) end
    end
  end
  UI.poll = UI.poll + step
  if UI.poll >= 1 then
    UI.poll = 0
    local w, h = uiCanvas()
    if math.abs(w - UI.w) > 1 or math.abs(h - UI.h) > 1 then
      UI.w, UI.h, UI.s = w, h, math.min(w / 1280, h / 720, 1.25)
      uiRelayout()
      log('hud resize canvas=' .. math.floor(w) .. 'x' .. math.floor(h))
    end
  end
  -- 时间同步已删除（2026-10-31 用户口径）：Lua 不再上报帧时长。
  -- 内核积分步长读取球实体变量 fb_dt；服务端渲染使用 fb_dur，不由 UI 帧率推导。
  local s = math.floor(G.t)
  if s ~= G.sec then
    G.sec = s
    renderTimer()
  end
  if G.toastT > 0 then
    G.toastT = G.toastT - step
    if G.toastT <= 0 then
      G.toastT = 0
      setText(STYLE.toast.name, '')
    end
  end
  if G.stateT > 0 then
    G.stateT = G.stateT - step
    if G.stateT <= 0 then G.stateT = 0; setText(STYLE.state.name, '') end
  end
end

function OnDestroy()
  -- These controls are preplaced children. The host owns their destruction.
  ROUTE.pending = nil
end
