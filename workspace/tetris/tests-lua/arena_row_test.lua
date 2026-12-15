-- 逐格而非只测往返：若两端在同一位截断，必须由独立的线上预期值抓住。
local root = os.getenv('TETRIS_ROOT') or '.'
local cfg = assert(loadfile(root .. '/lua/tetris/config.lua'))()
local W = assert(loadfile(root .. '/lua/tetris/core_arena_wire.lua'))().new {config = cfg}
local cases = 0
local function check(cols, dense, n, j, col, color)
  local words = {}
  for i = 1, n do words[i] = 0 end
  local row = { [col] = W.idColor(color) }
  words[j] = W.rowWord(row, cols)
  assert(words[j] ~= 0 and words[j] == W.rowWord(row, cols))
  local pack = dense and W.packRowsDense or W.packRowSub
  local unpackRows = dense and W.unpackRowsDense or W.unpackRowSub
  local c, d, e, f, g = pack(2, 17, words, cols)
  local lanes, expected = {d,e,f,g}, {0,0,0,0}
  local width = dense and 30 or 22
  local stride = dense and cols * 4 or math.ceil(cols * 4 / 22) * 22
  -- 独立按每一位寻址，跨 22/30 位载荷边界时不拼整行。
  for bit = 0, 3 do
    local pos = (j - 1) * stride + (col - 1) * 4 + bit
    local at = math.floor(pos / width) + 1
    if color & (1 << bit) ~= 0 then expected[at] = expected[at] + 2 ^ (pos % width) end
  end
  for k = 1, 4 do assert(lanes[k] == expected[k], 'payload mismatch at lane ' .. k) end
  local back = unpackRows(c,d,e,f,g,cols)
  assert(back.board == 2 and back.start == 17 and back.count == n)
  for i = 1, n do
    local r = back.rows[16 + i]
    assert(#r == cols and W.rowWord(r, cols) == words[i])
    for p = 1, cols do assert(r[p] == ((i == j and p == col) and row[col] or 0)) end
  end
  cases = cases + 1
end
for cols = 10, 16 do
  assert(W.rowWord({},cols) == 0 and W.rowWord(nil,cols) == 0)
  for _, dense in ipairs({false,true}) do
    local cap = dense and math.floor(120 / (cols * 4)) or (cols <= 11 and 2 or 1)
    for n = 1, cap do
      for j = 1, n do
        for col = 1, cols do
          for id = 1, 8 do check(cols, dense, n, j, col, id) end
        end
      end
    end
  end
end
assert(W.unpackRowSub(1 | (2 << 10),0,0,0,0,16).invalid)
assert(W.unpackRowsDense(8 | (3 << 10),0,0,0,0,10).invalid)
print('arena_row: ' .. cases .. ' single-cell vectors passed, 10..16 columns, ROW and ROWX')

-- 活动块按掩码紧排，落点则按原槽位寻址；含前部空槽、满四槽和旧包回退。
for mask = 0, 15 do
  local pieces, ghosts = {}, {}
  for s = 1, 4 do
    if mask & (1 << (s - 1)) ~= 0 then
      pieces[s] = { name='I', x=s-2, y=1, rot=1, boxCells={{1,3},{2,3},{3,3},{4,3}} }
      ghosts[s] = { x=s-2, y=10+s }
    end
  end
  local function receive(gh) return W.unpackPieceSub(W.packPieceSub(2,pieces,gh)) end
  local plain, merged, empty = receive(nil), receive(ghosts), receive({})
  assert(not plain.ghostInPiece and merged.mask == mask and merged.board == 2)
  assert(merged.ghostInPiece == (mask ~= 15))
  if mask ~= 15 then assert(empty.ghostInPiece and next(empty.ghosts) == nil) end
  for s = 1, 4 do
    assert(merged.words[s] == plain.words[s] and merged.shifts[s] == plain.shifts[s])
    if merged.ghostInPiece then
      local g = merged.ghosts[s]
      if pieces[s] then assert(g.x == pieces[s].x and g.y == ghosts[s].y)
      else assert(g == nil) end
    end
  end
  assert(not receive({{x=-1, y=32}}).ghostInPiece)
  assert(not receive({{x=1, y=18}}).ghostInPiece)
end
print('PIECE: all 16 masks, negative anchors, empty, full and legacy fallback passed')
