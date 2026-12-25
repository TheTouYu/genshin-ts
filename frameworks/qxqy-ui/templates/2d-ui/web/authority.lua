-- The server owns the turn queue and accepts at most one operation per revision.
-- It never loads the images, view or browser hooks.
local game=Room.new(Theme,Rules)
function event(kind,p,op,rev)
  local ok,why
  if kind=='join' then ok,why=Room.join(game,p)
  elseif kind=='leave' then ok,why=Room.leave(game,p)
  elseif kind=='act' then ok,why=Room.act(game,p,op,rev)
  else return false,'事件不存在',game.rev end
  return ok,why,game.rev
end
