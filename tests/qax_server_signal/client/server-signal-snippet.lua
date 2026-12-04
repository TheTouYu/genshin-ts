-- tests/qax_server_signal/client/server-signal-snippet.lua
-- C-SERVER-SIGNAL 客户端侧片段：RegisterServerSignalHandler 真实回调 + deferred 断言。
-- 目标：把 qianxing/lua/tests 里 C-SERVER-SIGNAL 从 partial 抬到 supported（回调确实被服务端信号触发）。
--
-- 配套服务端图：tests/qax_server_signal/src/graph.ts（挂关卡实体 1094713345，图 1073741825）
--   ① 关卡实体创建时发 qax_pong(value=1111)                       —— 启动路径
--   ② 收到客户端 qax_ping(value) 回 qax_pong(value + 1)            —— 客户端触发路径（推荐断言用）
--
-- 集成点（Lead 在 gf-wt/lua 仓库做，本文件只做参考片段，不改游戏仓库）：
--   A) 文件顶部定义探针表 + handler（chunk 级 global，和 qax_invoke_hits 同款做法）；
--   B) 用本文件的 BEHAVIOR['Script.method.RegisterServerSignalHandler'] 替换
--      qianxing/lua/tests/api-suite-behavior2.lua:1273 的现有实现（原来只 pcall register，
--      注释写 '_trigger=server_graph'，没验回调）；
--   C) 建议再加一条独立 case 'ServerSignal.callback.pong'（见文件末尾）作为「后来者断言」，
--      这样即使注册瞬间的启动信号被错过，ping 回环也能在 0.5s 内落地。

-- ---------------------------------------------------------------------------
-- A) 探针表 + handler（放在 behavior 文件顶部，所有 BEHAVIOR 之前）
-- ---------------------------------------------------------------------------
qax_srv_sig = qax_srv_sig or { count = 0, last = nil, name = nil, at = nil }

local function qax_srv_sig_on_pong(signalName, signalParams)
  qax_srv_sig.count = qax_srv_sig.count + 1
  qax_srv_sig.name = signalName
  qax_srv_sig.last = signalParams and signalParams[1] or nil
end

-- 注册只做一次（在 OnInit 或 suite 第一条 signal case 里；Unregister 会把 handler 清掉，
-- 所以不要用现有的「注册后立刻注销」写法去验触发）。
local function qax_srv_sig_ensure_registered()
  if qax_srv_sig.registered then return end
  local ok = pcall(function() script:RegisterServerSignalHandler('qax_pong', qax_srv_sig_on_pong) end)
  qax_srv_sig.registered = ok
end

-- 发 ping：qax_ping 的 schema 是 [value:int]；value=41，期望服务端回 qax_pong(42)。
local function qax_srv_sig_send_ping(value)
  local ok, err = pcall(function()
    local s = game.ServerSignal('qax_ping')
    s:AddInt(value)
    s:SendSignal()
  end)
  return ok, err
end

-- ---------------------------------------------------------------------------
-- B) 替换 api-suite-behavior2.lua 的 Script.method.RegisterServerSignalHandler
--    （deferred：注册 → 发 ping → 0.5s 后看回调）
-- ---------------------------------------------------------------------------
BEHAVIOR['Script.method.RegisterServerSignalHandler'] = function(T)
  qax_srv_sig_ensure_registered()
  local before = qax_srv_sig.count
  local sent, sendErr = qax_srv_sig_send_ping(41)
  T.after(0.5, function()
    local got = qax_srv_sig.count
    local last = qax_srv_sig.last
    local lastText = tostring(last)
    local ok = qax_srv_sig.registered == true and sent == true and got > before and lastText == '42'
    -- 启动路径（value=1111）先到时，count 可能已经 >0 但 last 不是 42；也接受 last==1111 且
    -- 后续再补一次 ping。这里以 value=42 为强判据，report 里带实际值便于分诊。
    return ok,
      'reg=' .. tostring(qax_srv_sig.registered) ..
      '_sent=' .. tostring(sent) .. (sendErr and ('_err=' .. tostring(sendErr)) or '') ..
      '_before=' .. tostring(before) .. '_after=' .. tostring(got) ..
      '_last=' .. lastText .. '_name=' .. tostring(qax_srv_sig.name)
  end)
  return 'deferred'
end

-- ---------------------------------------------------------------------------
-- C) 独立「后来者断言」case（可选，但推荐）：
--    单条 case 也可以自己 ping + 等 0.5s，不依赖前面 case 的副作用顺序。
-- ---------------------------------------------------------------------------
BEHAVIOR['ServerSignal.callback.pong'] = function(T)
  if T.cap('C-SERVER-SIGNAL') == 'missing' then return 'skip', 'cap:C-SERVER-SIGNAL' end
  qax_srv_sig_ensure_registered()
  local before = qax_srv_sig.count
  local sent = qax_srv_sig_send_ping(41)
  T.after(0.5, function()
    local got = qax_srv_sig.count
    local ok = sent and got > before and tostring(qax_srv_sig.last) == '42'
    return ok, 'sent=' .. tostring(sent) .. '_before=' .. tostring(before) .. '_after=' .. tostring(got) ..
      '_last=' .. tostring(qax_srv_sig.last)
  end)
  return 'deferred'
end

-- ---------------------------------------------------------------------------
-- D) 真机第一轮可用「独立探针脚本」代替 suite 集成（脚本映射挂 UI 容器 1073742503）：
--    直接挂到现有 client script 上，日志里搜 '[qax-srv-sig]'。
-- ---------------------------------------------------------------------------
--[[
local PROBE = { pongs = {}, pings = 0, armed = false, t = 0 }

local function on_pong(name, params)
  table.insert(PROBE.pongs, { name = name, value = params and params[1] })
  print(string.format('[qax-srv-sig] recv name=%s value=%s n=%d',
    tostring(name), tostring(params and params[1]), #PROBE.pongs))
end

function OnStart()
  local ok = pcall(function() script:RegisterServerSignalHandler('qax_pong', on_pong) end)
  print('[qax-srv-sig] register=' .. tostring(ok))
  script:EnableUpdate(true)
end

function OnUpdate(dt)
  PROBE.t = PROBE.t + dt
  -- 每 1s 发一次 ping(value=41)，直到收到 pong(42)
  if PROBE.t >= 1.0 then
    PROBE.t = 0
    PROBE.pings = PROBE.pings + 1
    local ok = pcall(function()
      local s = game.ServerSignal('qax_ping')
      s:AddInt(41)
      s:SendSignal()
    end)
    print(string.format('[qax-srv-sig] ping n=%d sent=%s pongs=%d', PROBE.pings, tostring(ok), #PROBE.pongs))
  end
end

function OnDestroy()
  print(string.format('[qax-srv-sig] summary pings=%d pongs=%d', PROBE.pings, #PROBE.pongs))
end
--]]
