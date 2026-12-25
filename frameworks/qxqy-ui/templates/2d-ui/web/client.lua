-- Each module above this bridge is a direct copy of the native build's source.
local game
function boot(hasHost)
  game=App.new(Theme,Rules,Room,View,{online=hasHost,service=service,send=send,record=record,cue=cue})
  for i,n in ipairs(View.landscape(Art)) do paint(i,table.unpack(n)) end
  Art=nil
  return Theme.title,Theme.kind,Theme.seed
end
function best(i,n,stars) game.u.best[i],game.u.medals[i]=n,stars end
function network(p) game.network(p) end
function leave() game.localGame('solo',1) end
function inform(text) game.notify(text) end
function event(kind,p,op,rev) return game.event(kind,p,op,rev) end
function input(op) game.input(op) end
function key(k) game.key(k) end
function frame(dt)
  game.step(dt)
  local n,dirty=game.visit(paint)
  if not dirty then return n,false end
  local r=game.r
  local b=r.boards[1]
  return n,true,r.phase,r.mode or '',r.rev,r.turn or 0,game.u.me,r.level,game.u.dialog or '',
    game.u.hint or 0,b and b.used or 0,game.u.pulse or 0,r.host or 0,game.u.coach or 0,
    game.u.medals[r.level] or 0,game.u.assisted or false,b and b.status or '',game.u.sound
end
