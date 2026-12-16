local Render = dofile('lua/tetris/render.lua')

-- 用 sheet 记录实际放置顺序，排除创建引擎控件时的额外查层。
local function check(nodes, expected, linear)
  local placed, calls = {}, 0
  local sheet = {place = function(n) placed[#placed + 1] = n.key end}
  local layers = {order = function(name)
    calls = calls + 1
    return ({hud = 20, floor = 0, alias = 20, front = 51})[name]
  end}
  local original = {}
  for i, node in ipairs(nodes) do node.sheet = sheet original[i] = node end
  Render.new({platform = {}, layers = layers}).apply(nodes)
  assert(table.concat(placed, ',') == expected, table.concat(placed, ','))
  if linear then assert(calls == #nodes, calls) end
  for i, node in ipairs(nodes) do assert(original[i] == node) end
end

local list = {motion = {}, {key='z'}, {key='top', layer='front'}, {key='base', layer='floor'},
  {key='a', layer='alias'}, {key='b', seq=5}}
check(list, 'base,z,a,b,top', true)
list[1], list[4] = list[4], list[1]
check(list, 'base,z,a,b,top')
check({motion={}, {key='z', seq=7}, {key='b', seq=7}, {key='a'}}, 'a,b,z')
check({{key='z', seq=5}, {key='a'}}, 'a,z')
check({motion={}}, '', true)
