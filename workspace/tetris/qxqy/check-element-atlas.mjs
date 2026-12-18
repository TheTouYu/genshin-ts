// Exercise the local atlas template, including changes to chapter count, layout and POV.
// node qxqy/check-element-atlas.mjs <playtest.html> <new-report-dir>
import fs from 'node:fs'
import path from 'node:path'
import {pathToFileURL} from 'node:url'
import {spawnSync} from 'node:child_process'
import assert from 'node:assert/strict'
const [file,folder]=process.argv.slice(2)
assert(file&&folder,'check-element-atlas.mjs <playtest.html> <new-report-dir>')
const edge=process.env.ATLAS_BROWSER||'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'
assert(fs.statSync(edge).isFile(),'set ATLAS_BROWSER to an installed Chromium executable')
const cwd=path.resolve(folder),page=path.resolve(file)
const html=fs.readFileSync(page,'utf8')
const template=fs.readFileSync(new URL('./element-atlas.html',import.meta.url),'utf8')
const [left,right]=template.split('__HERE__')
assert(html.startsWith(left)&&html.endsWith(right),'expected the current local template')
const data=html.slice(left.length,-right.length)
assert(!data.includes('<'),'unsafe embedded data')
const {chapters,assets,fp}=JSON.parse(data)
assert(chapters.length>0&&chapters.length<=9)
assert(assets.every(s=>/^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(s)))
const views=chapters.flatMap(c=>c.steps).flatMap(t=>t.views)
assert.equal(new Set(views.map(v=>v.id)).size,assets.length,'unreferenced pictures')
fs.mkdirSync(path.dirname(cwd),{recursive:true})
fs.mkdirSync(cwd)
console.log(fp,chapters.length,'chapters',assets.length,'PNG',views.length,'views')
const test=path.join(cwd,'reader-audit.html')
fs.writeFileSync(test,html.replace('</body>',`<script>
const probes=assets.map(a=>{const p=new Image();p.src=a;return p})
window.addEventListener('load',()=>{
 const done=message=>{document.body.replaceChildren();const result=document.createElement('output');result.innerText=message;document.body.append(result);if(window.parent!==window)parent.postMessage(message,'*')}
 const assert=(x,m)=>{if(!x)throw new Error(m)}
 try{
 let shots=0
 for(let i=0;i<chapters.length;i++){
 $('nav').children[i].click()
 assert(c===i,'nav')
 for(let j=0;j<chapters[i].steps.length;j++){
 $('.move').children[j].click();assert(s===j,'step')
 for(let z=0;z<current().views.length;z++){
 $('.views').children[z].click();assert(z===r,'role')
 assert($('#shot').src===assets[current().views[z].id]&&probes[current().views[z].id].naturalWidth>=1200,'shot '+key())
 assert(document.body.scrollWidth<=innerWidth,'overflow '+key()+' width='+document.body.scrollWidth+' innerWidth='+innerWidth)
 assert($('#frame').getBoundingClientRect().width>=innerWidth*.5,'shot width')
 assert(!document.querySelector('#frame').textContent.trim(),'unwanted text')
 shots++
 }
 }
 }
 assert(shots===${views.length},'shots')
 document.dispatchEvent(new KeyboardEvent('keydown',{key:String(chapters.length)}));assert(c===chapters.length-1,'last topic')
 $('nav').children[0].click()
 $('#frame').click();assert($('#large').open,'zoom')
 document.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight'}));assert(s===1&&$('#full').src===$('#shot').src,'arrows')
 $('#closeImg').click();$('#notes').click();assert($('#notebook').open,'notes')
 $('#draft').value='草稿 1';$('#draft').dispatchEvent(new Event('input'))
 $('#closeNotes').click();$('#next').click();$('#notes').click();assert($('#draft').value!=='草稿 1','separate')
 $('#closeNotes').click();$('#prev').click();$('#notes').click();assert($('#draft').value==='草稿 1','remember')
 done('PASS '+shots+' width '+innerWidth)
 }catch(e){done('FAIL '+e.message)}
})
</script></body>`))
for (const [w,h,hash] of [[320,940,'1-1-1'],[1440,900,'1-3-2'],[390,1060,'2-3-3'],[1024,820,'7-4-2']]){
 const profile=fs.mkdtempSync(path.join(cwd,'profile-'))
 const run=(file,args)=>{
 const r=spawnSync(edge,['--headless=new','--disable-background-networking','--no-first-run','--disable-default-apps','--disable-extensions','--disable-gpu','--disable-sync','--user-data-dir='+profile,'--hide-scrollbars','--window-size='+w+','+h,'--virtual-time-budget=4000',...args,file],{cwd,windowsHide:true,timeout:55000,encoding:'utf8',maxBuffer:Math.max(html.length*2,35000000)})
 assert.equal(r.status,0,r.error?.message+' '+r.stderr?.slice(0,220))
 return r.stdout
 }
 function address(source,anchor,isTest){
   if(!isTest&&w>=500)return pathToFileURL(source).href+anchor
   const frame=path.join(cwd,'wrap-'+(isTest?'test':'shot')+'.html')
   fs.writeFileSync(frame,'<!doctype html><meta charset="utf-8"><style>*{padding:0;margin:0;border:none}iframe{display:block}</style><script>addEventListener("message",e=>{if(e.source!==frames[0])return;const o=document.createElement("output");o.innerText=e.data;document.body.replaceChildren(o)})</script><iframe src="'+path.basename(source)+anchor+'" width="'+w+'" height="'+h+'"></iframe>')
   return pathToFileURL(frame).href
 }
 run(address(page,'#'+hash,false),['--screenshot='+path.join(cwd,'review-'+w+'.png')])
 const body=run(address(test,'',true),['--dump-dom'])
 const result=body.match(/<output>([^<]+)<\/output>/)?.[1]
 console.log(result)
 assert.equal(result,'PASS '+views.length+' width '+w)
}
