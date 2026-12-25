-- One water cell is used by the normal shot, another by the four-cell link.
-- No re-skins: keep only boards where reserving a different drop changes the attainable score.
local B={}
local function inside(x,a)return x>=a and x<a+4 end
local function encode(a,b,c,d)
 local cells={}
 for i=1,10 do cells[i]=(i==a or i==b) and 'w' or (i==c or i==d) and '*' or '.' end
 return table.concat(cells)
end
function B.deal(line,d)
 local rock,stars={},{}
 assert(#line==10 and not line:find('[^w.*]'))
 for i=1,10 do
  local star=line:sub(i,i)=='*'
  if star then stars[#stars+1]={i,18} end
  rock[i]=star and '#' or '.'
 end
 local _,n=line:gsub('w','')
 assert(#stars==2 and n==2)
 d.rows={line:gsub('%*','#'),table.concat(rock),'##.###.###','####...###'}
 d.stars=stars;d.pattern=line
end
local function shift(a,b)
 return (b<a and 'A' or 'D'):rep(math.abs(b-a))
end
local function route(tap,water,c,d)
 local best=-1;local start
 for x=1,7 do
  if inside(water,x) and not inside(tap,x) then
   local score=(inside(c,x) and 1 or 0)+(inside(d,x) and 1 or 0)
   if score>best or score==best and math.abs(x-4)<math.abs(start-4) then best=score;start=x end
  end
 end
 if not start then return end
 return {score=best,shot=tap,skill=start,first=shift(4,tap)..'m'..shift(tap,start)..'E',
  reverse=shift(4,start)..'E'..shift(start,tap)..'m'}
end
function B.catalog()
 local rows={}
 for a=1,6 do for b=a+1,7 do
  for c=1,9 do for d=c+1,10 do
   if a~=c and b~=c and a~=d and b~=d then
    local l,r=route(a,b,c,d),route(b,a,c,d)
    if l and r and l.score~=r.score and math.max(l.score,r.score)==2 then
     local hi,lo=l.score>r.score and l or r,l.score>r.score and r or l
     rows[#rows+1]={line=encode(a,b,c,d),best=hi,other=lo}
    end
   end
  end end
 end end
 return rows
end
return B
