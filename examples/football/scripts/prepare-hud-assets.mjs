import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {cloneUiControl,listUiControls} from '../../../dist/src/cli/gil_ui.js'
import {parseRoot9} from '../../../dist/ui/src/record.js'
import {collectUsedControlIds} from '../../../dist/ui/src/create.js'
const input=process.argv[2], output=process.argv[3]
assert(input&&output,'input and output GIL required')
let bytes=readFileSync(input)
const buttons=['fk_xm','fk_xp','fk_ym','fk_yp','fk_zm','fk_zp','fk_sm','fk_sp','fk_p1','fk_p2','fk_p3','fk_p4','fk_p5','fk_apply','fk_clear','fk_reset','fk_step',...Array.from({length:6},(_,i)=>'hud_k'+(i+1))]
const groups=[
 [1073742546,'image',['_plate_score','_plate_force','_plate_force_head','_force_tab_mid','_force_tab_left','_force_tab_right',...['x','y','z','s'].map(x=>'_plate_row_'+x),...buttons.map(x=>'_bg_'+x)]],
 [1073741866,'text',['_force_help',...['x','y','z','s'].map(x=>'_axis_'+x),'_force_limit','_fold']],
 [1073742539,'cursor',['_fold_hit']]
]
const used=collectUsedControlIds(parseRoot9(bytes)), added=[]
for(const [source,kind,names] of groups) for(const name of names){
 assert(!listUiControls(bytes).some(x=>x.name===name),'duplicate '+name)
 let id=1073741825
 while(used.has(id))id++
 used.add(id)
 bytes=cloneUiControl(bytes,source,{id,parentId:1073741863,name,position:[-10000,-10000],size:[1,1]}).bytes
 added.push({name,id,kind,source})
}
writeFileSync(output,bytes)
const inventory=listUiControls(bytes)
for(const a of added)assert(inventory.some(x=>x.name===a.name&&x.id===a.id&&x.layoutId===1073741863))
writeFileSync(output+'.ui.json',JSON.stringify({controls:inventory,added},null,2))
console.log(JSON.stringify({output,added:added.length,controls:inventory.length}))
