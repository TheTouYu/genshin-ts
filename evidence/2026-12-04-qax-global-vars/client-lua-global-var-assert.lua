-- C-GLOBAL-VAR 客户端 Lua 断言片段（测试床地图 1073741852「QAX API 测试台」）
--
-- 前置（宿主侧已产出候选 GIL，需由 Lead/用户在安全窗口写入地图后试玩）：
--   玩家模板 prefabId 1086324737（base 1000000）：qax_player_var: int = 7
--     → Enum.CustomVariableEntityType.PlayerSelf
--   角色模板 prefabId 1090519041（base 1000001）：qax_avatar_var: int = 9
--     → Enum.CustomVariableEntityType.AvatarSelf
--   写入位置（GIL payload）：模板定义 4.1.8.11 + 全部模板实例容器 5.1.7.11
--   宿主证据：E:/h/genshin-ts/evidence/2026-12-04-qax-global-vars/
--
-- 协议：qianxing/lua/tests/API-TEST-CONTRACT.md §3
--   [qax-test] case=<id> pass=1|0 expect=<无空格> actual=<无空格>
-- 用法：把断言函数内联进即将登记的客户端脚本（或 api-runner 的 OnStart 尾部），只需跑一次。

local function qax_global_var_probe()
  local function read_var(entity_type, name)
    local ok, value = pcall(function()
      return game.GetGlobalCustomVariableValue(entity_type, name)
    end)
    if not ok then
      return nil, tostring(value)
    end
    return value
  end

  local level_var, level_err = read_var(Enum.CustomVariableEntityType.Level, "qax_level_var")
  local player_var, player_err = read_var(Enum.CustomVariableEntityType.PlayerSelf, "qax_player_var")
  local avatar_var, avatar_err = read_var(Enum.CustomVariableEntityType.AvatarSelf, "qax_avatar_var")

  -- expect/actual 不得含空格：用 level=42_player=7_avatar=9 形式。
  local actual = string.format(
    "level=%s_player=%s_avatar=%s",
    tostring(level_var),
    tostring(player_var),
    tostring(avatar_var)
  )
  local errors = ""
  if level_err or player_err or avatar_err then
    errors = string.format(
      " err=%s_%s_%s",
      tostring(level_err or "nil"),
      tostring(player_err or "nil"),
      tostring(avatar_err or "nil")
    )
  end

  -- Level 期望 42（已真机验证）；PlayerSelf 期望 7 / AvatarSelf 期望 9（本轮候选 GIL 声明）。
  local pass = 1
  if level_var ~= 42 then pass = 0 end
  if player_var ~= 7 then pass = 0 end
  if avatar_var ~= 9 then pass = 0 end

  print(string.format(
    "[qax-test] case=game.method.GetGlobalCustomVariableValue pass=%d expect=level=42_player=7_avatar=9 actual=%s%s",
    pass,
    actual,
    errors
  ))
  return pass == 1
end

-- 生命周期挂钩（按 c2s 真机相位：OnInit→OnEnable→OnStart；变量在 OnStart 读取最稳）。
-- 若宿主脚本已有 OnStart，请把 qax_global_var_probe() 追加到其尾部，不要覆盖原实现。
function OnStart()
  qax_global_var_probe()
end

-- 单独跑本文件时便于本地排查（真机以 f23 日志中的 [qax-test] 行为唯一判据）。
