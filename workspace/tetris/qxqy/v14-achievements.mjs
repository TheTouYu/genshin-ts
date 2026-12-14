// Build a spec from this map, preserving its existing flags, progress ids and extreme icon.
import {readFileSync,writeFileSync} from 'node:fs'
import {readAchievements} from '../../../dist/src/cli/gil_achievements.js'
import assert from 'node:assert/strict'
const [original, spec, result] = process.argv.slice(2)
const source = readAchievements(readFileSync(original))
const {image,imageBytes,...extreme} = source.extreme
const {normal,flags} = source
assert(image?.length && flags.f6===1)
const roles=['全操作','行动手','旋转手']
const entries=roles.map((role,i)=>({id:i+7,name:role+'初试',desc:`以${role}身份完成一局正式对局。`,hidden:true,count:1,rarity:'bronze'}))
for(const entry of entries){
  const old=normal.find(row=>row.id===entry.id)
  if(old) assert.deepEqual(old,entry)
  else normal.push(entry)
}
if (!result) writeFileSync(spec,JSON.stringify({normal,flags,extreme}),{flag:'wx'})
else {
  const back=readAchievements(readFileSync(result))
  assert.deepEqual(back,source)
  console.log('Achievements preserved:',normal.length,'normal, extreme icon bytes:',image.length,flags)
}
