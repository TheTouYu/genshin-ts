--[[==========================================================================
 tests-lua/src_contract_test.lua —— 源码级「返回值契约」扫描（秒级，L0 自动跑）
 跑法：node qxqy/run-l0.mjs contract     （全量 L0 也包含它）

 由来（2026-12-10 真机「大厅不弹」）：main.lua 装配控制器时写成
     selfNo = function() FN.lobbySelf() end      -- 少了 return
 注入方少一个 return ⇒ 消费方 tonumber(selfNo()) 变成 tonumber() 无参 ⇒
 抛 bad argument，又被裸 pcall 吞掉 ⇒ 大厅屏不建、ACK 不发、服务端等 60s 兜底。

 规则（零误报优先）：
   R1  单行 lambda 的 body **恰好是一个裸调用**，且键在 VALUE_CBS（消费方把返回值当值用）
       ⇒ 必须写成 return。裸调用的 void 回调（onClick/log/tick…）不在名单里，不受影响。
   R1b 多行 lambda 同上：到配对的 end 为止找不到 return ⇒ 报。
   R2  tonumber(零参调用) ⇒ 报。被调方返回 0 个值时 tonumber() 就是无参抛错；
       写法改成先 local v = f() 再 tonumber(v)（保持 nil 语义），或 tonumber(f() or 0)。

 自证：内置「必须报 / 必须放行」样本，规则静默失效即报红（防止闸门变成绿灯摆设）。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and ('  :: ' .. tostring(extra)) or ''))
  end
end

-- 必须返回值的注入回调：键 → 「消费方正在用它的返回值」的证据片段。
-- 证据必须能在源码里找到，否则说明名单腐烂（消费方已不再取值）⇒ 报红要求删名。
local VALUE_CBS = {
  selfNo = 'tonumber(selfNo(',
  read = 'pcall(read)',
  now = 'spec.now',
  random = 'spec.random',
  Wof = 'S.Wof()',
  Hof = 'S.Hof()',
}

local function readAll(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local s = f:read('*a')
  f:close()
  return s
end

local function listDir(pat)
  local out = {}
  local p = io.popen('dir /b ' .. pat .. ' 2>nul')
  if not p then return out end
  for line in p:lines() do
    line = line:gsub('\r', '')
    if line ~= '' then out[#out + 1] = line end
  end
  p:close()
  return out
end

local FILES = {}
for _, f in ipairs(listDir('lua\\*.lua')) do FILES[#FILES + 1] = 'lua/' .. f end
for _, f in ipairs(listDir('lua\\tetris\\*.lua')) do FILES[#FILES + 1] = 'lua/tetris/' .. f end

----------------------------------------------------------------------------
-- 规则本体（纯函数：吃「文件路径 + 行数组」，吐违规列表；自证样本也走它）
----------------------------------------------------------------------------
local function scanLines(name, lines)
  local out = {}
  local function bad(ln, rule, text)
    out[#out + 1] = { file = name, line = ln, rule = rule, text = text }
  end
  for i, line in ipairs(lines) do
    -- R1 单行：key = function(args) BODY end[,]
    local key, rest = line:match('^%s*([%w_]+)%s*=%s*function%s*%b()%s*(.-)%s*$')
    if key and VALUE_CBS[key] then
      local inner = rest and rest:match('^(.-)%s*end,?$')
      -- body 恰好是一个裸调用（X 或 a.b:c 后面紧跟括号）⇒ 少写 return
      if inner and inner:match('^[%a_][%w_%.%:]*%b()$') then
        bad(i, 'R1 少 return', line)
      end
    end
    -- R1b 多行：key = function(args) 换行 …… end
    local key2 = line:match('^%s*([%w_]+)%s*=%s*function%s*%b()%s*$')
    if key2 and VALUE_CBS[key2] then
      local hasReturn, closed = false, false
      for j = i + 1, math.min(i + 25, #lines) do
        local l2 = lines[j]
        if l2:find('%f[%a]return%f[%A]') then hasReturn = true end
        if l2:match('^%s*end,?%s*$') then closed = true break end
      end
      if closed and not hasReturn then bad(i, 'R1b 多行少 return', line) end
    end
    -- R2 tonumber(零参调用)
    local init = 1
    while true do
      local s, e = line:find('tonumber%s*%(', init)
      if not s then break end
      local depth, j = 1, e + 1
      while j <= #line and depth > 0 do
        local c = line:sub(j, j)
        if c == '(' then depth = depth + 1
        elseif c == ')' then depth = depth - 1 end
        j = j + 1
      end
      local arg = line:sub(e + 1, j - 2):gsub('^%s+', ''):gsub('%s+$', '')
      if arg:match('^[%a_][%w_%.%:]*%(%)$') then bad(i, 'R2 tonumber 直接吃零参调用', line) end
      init = (j > init) and j or (init + 1)
    end
  end
  return out
end

local function scanFile(path)
  local src = readAll(path)
  if not src then return nil end
  -- 注释不参与判定：块注释整体删掉、行注释按行清空（清空而不是删行，行号才对得上）。
  -- 首跑就踩到：本文件自己的注释里写着 tonumber(f())。副作用只会是「注释里藏违规」漏报，可接受。
  src = src:gsub('%-%-%[%[.-%]%]', '')
  local lines = {}
  for l in (src .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = l end
  for i = 1, #lines do
    if lines[i]:match('^%s*%-%-') then lines[i] = '' end
  end
  return scanLines(path, lines), src
end

----------------------------------------------------------------------------
-- ① 真源码扫描
----------------------------------------------------------------------------
ok(#FILES >= 40, '扫描范围：lua/ + lua/tetris/ 的 .lua（' .. #FILES .. ' 个文件）', #FILES)

local corpus = ''
local violations = {}
for _, f in ipairs(FILES) do
  local v, src = scanFile(f)
  if v then
    corpus = corpus .. src
    for _, x in ipairs(v) do violations[#violations + 1] = x end
  end
end

-- ② 名单腐烂检查：每个 VALUE_CBS 的证据必须仍在源码中
for key, ev in pairs(VALUE_CBS) do
  ok(corpus:find(ev, 1, true) ~= nil,
    '契约名单有效：' .. key .. ' 的消费侧证据仍在（' .. ev .. '）', ev)
end

-- ③ 违规为空
do
  local detail = {}
  for _, x in ipairs(violations) do
    detail[#detail + 1] = x.file .. ':' .. x.line .. ' [' .. x.rule .. '] ' .. x.text:gsub('^%s+', '')
  end
  ok(#violations == 0,
    '真源码无返回值契约违规（R1/R1b/R2）', table.concat(detail, '\n      '))
  if #violations > 0 then
    print('  违规明细：')
    for _, d in ipairs(detail) do print('    ' .. d) end
  end
end

----------------------------------------------------------------------------
-- ④ 判定力自证：规则必须能抓住 2026-12-10 那次事故的原始写法
----------------------------------------------------------------------------
local function check(src) return scanLines('<sample>', { src }) end
ok(#check('        selfNo = function() FN.lobbySelf() end,') == 1,
  '自证 R1：selfNo = function() FN.lobbySelf() end（事故原文）必须报')
ok(#check('        selfNo = function() return FN.lobbySelf() end,') == 0,
  '自证 R1：补 return 后必须放行')
ok(#check('        onClick = function() FN.foo() end,') == 0,
  '自证 R1：void 回调（onClick 不在名单）必须放行')
ok(#check('      local n = tonumber(selfNo())') == 1,
  '自证 R2：tonumber(selfNo()) 必须报')
ok(#check('      local n = tonumber(selfNo() or 0)') == 0,
  '自证 R2：tonumber(selfNo() or 0) 必须放行')
ok(#check('      local v = S.Wof() local W = tonumber(v)') == 0,
  '自证 R2：先落地成局部变量再 tonumber 必须放行')

print(string.format('== src_contract_test: %d passed, %d failed ==', pass, fail))
if fail > 0 then os.exit(1) end
