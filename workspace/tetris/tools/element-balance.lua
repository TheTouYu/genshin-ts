-- lua53 tools/element-balance.lua 24 [可选的历史版目录，含 lua/ 和 play.lua]
-- 同样的操作者参数分场景试算。以当时的脚本和物理规则为准，非同一盘录像。
local reference=arg[2]
if reference then package.path=reference..'/?.lua;'..package.path end
arg[2]=nil
local E=require('lua.tetris.core_element')
local fx,apply,impact,clear=E.fx,E.apply,E.impact,E.clear
local context='other'
local groups={}
local function inc(key,label,n)
  local d=groups[key] or {}
  groups[key]=d
  d[label]=(d[label] or 0)+n
end
function E.fx(c,k,bi,d,e)
  local ev=fx(c,k,bi,d,e)
  local source=ev.gift and 'gift' or c.air and 'air' or context
  if k=='reaction' then inc(source,ev.label,1)
  elseif k=='hit' then inc(source,'HP',ev.amount or 0);inc(source,'SHIELD',ev.blocked or 0)
  elseif k=='heal' then inc(source,'HEAL',ev.amount or 0)
  elseif k=='shot' then inc(source,'shot',1) end
  return ev
end
function E.impact(c,bi,x,el,left,power,...)
  local saved=context;context=power and 'bloom' or 'gift'
  inc(context,'arrived',1)
  local a=impact(c,bi,x,el,left,power,...)
  context=saved;return a
end
function E.clear(c,bi,r,...)
  local saved=context;context='clear'
  local x=clear(c,bi,r,...)
  context=saved;return x
end
function E.apply(c,bi,r,x,src)
  local saved=context
  if src.gift then context='gift'
  elseif src.spread and context~='gift' then context='swirl'
  elseif src.piece then context='land' end
  local a=apply(c,bi,r,x,src)
  context=saved;return a
end
dofile(reference and (reference..'/play.lua') or 'tools/element-playtest.lua')
for _,key in ipairs({'land','clear','gift','bloom','swirl','air','other'}) do
 local t={}
 for label,k in pairs(groups[key] or {}) do t[#t+1]=label..'='..k end
 table.sort(t)
 print(key,table.concat(t,' '))
end
if not reference then assert((groups.gift.HP or 0)==0 and groups.gift.arrived>0,'gift damage audit') end
