-- qxqy_ui 框架自测入口（L0，纯逻辑，不需要模拟器）
--
-- 跑法（两种宿主都能跑）：
--   Linux/macOS : lua5.3 tests/run_all.lua
--   Windows     : lua53 tests\run_all.lua        （或 lua5.3，二者自动探测）
-- 解释器也可显式指定：QxqyLua=/path/to/lua5.3 lua5.3 tests/run_all.lua
--
-- 2026-12-02 修（Windows）：旧版用 POSIX 前缀语法 'QxqyUiRoot=... lua5.3 x.lua'，
-- 而 Windows 上 Lua 的 os.execute 走 cmd.exe，前缀赋值会被当成命令名（报
-- "'QxqyUiRoot' is not recognized..."，6 个文件全部 FAILED 但没人看 stderr）。
-- 现在按 package.config 判宿主：Windows 用 'set "VAR=..." && exe'，POSIX 用前缀赋值；
-- 并自动探测解释器名（Windows 常装成 lua53.exe，POSIX 常装成 lua5.3）。

local here = (arg and arg[0] or 'tests/run_all.lua'):match('^(.*)[/\\][^/\\]*$') or '.'
local root = here .. '/..'
local is_windows = package.config:sub(1, 1) == '\\'

-- 探测可执行文件是否可用：成功返回 true（Lua 5.3 的 os.execute 成功返回 true；兼容返回 0 的实现）
local function probe(bin)
  local devnull = is_windows and 'nul' or '/dev/null'
  local ok = os.execute(string.format('%s -v >%s 2>&1', bin, devnull))
  return ok == true or ok == 0
end

local candidates = {}
local env_lua = os.getenv('QxqyLua')
if env_lua and env_lua ~= '' then candidates[#candidates + 1] = env_lua end
if is_windows then
  candidates[#candidates + 1] = 'lua53'      -- Windows 官方二进制常见名
  candidates[#candidates + 1] = 'lua5.3'
else
  candidates[#candidates + 1] = 'lua5.3'
  candidates[#candidates + 1] = 'lua53'
end
candidates[#candidates + 1] = 'lua'

local lua_bin
for _, bin in ipairs(candidates) do
  if probe(bin) then lua_bin = bin; break end
end
if not lua_bin then
  io.stderr:write('ERROR: 找不到 Lua 5.3 解释器（试过：' .. table.concat(candidates, ', ') .. '）\n')
  io.stderr:write('  修复：把 lua5.3/lua53 放进 PATH；或显式指定 QxqyLua=/path/to/lua5.3\n')
  os.exit(2)
end

local files = {
  'view_kit_test', 'scenes_test', 'app_test', 'platform_test',
  'view_node_lint_test', 'view_node_cover_test', 'backdrop_test', 'flow_test', 'recovery_test', 'lesson_test',
}
local fail = 0
for _, name in ipairs(files) do
  local script = string.format('%s/%s.lua', here, name)
  local cmd
  if is_windows then
    -- cmd.exe 会在启动子进程前先完成 set，子进程能读到新环境；同一行里的 %VAR% 才会提前展开（这里不用）
    cmd = string.format('set "QxqyUiRoot=%s" && %s "%s"', root, lua_bin, script)
  else
    cmd = string.format("QxqyUiRoot='%s' %s '%s'", root, lua_bin, script)
  end
  local ok = os.execute(cmd)
  if not (ok == true or ok == 0) then
    print(('FAILED %s'):format(name))
    fail = fail + 1
  end
end
print(fail == 0 and '== qxqy_ui framework: ALL GREEN ==' or '== qxqy_ui framework: FAILED ==')
os.exit(fail == 0 and 0 or 1)
