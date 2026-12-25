// @status: active (2026-12-25; assemble the review and generator entirely from local inputs)
import {buildSync} from 'esbuild'
import {readFileSync,writeFileSync} from 'node:fs'
import {join,resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'
import {parseArgs} from 'node:util'
import assert from 'node:assert/strict'
import {checkedKit} from '../../../frameworks/qxqy-ui/tooling/checked-kit.mjs'
import {portableGame,textZip} from '../../../frameworks/qxqy-ui/tooling/portable-game.mjs'
import {readReport} from '../../../frameworks/qxqy-ui/tooling/review-game.mjs'
import {render} from './review-page/reader.mjs'
import {checkReview} from './review-links.mjs'
import {referenceSet} from './review-page/reference.mjs'
import {rebuild} from './review-page/rebuild.mjs'
import {bundle} from './review-page/bundle.mjs'
import {choices} from './review-page/choices.mjs'

const root=dirname(fileURLToPath(import.meta.url))
const ui=join(root,'../../../frameworks/qxqy-ui')
const dir=join(root,'../docs/review-3.0')
const read=p=>readFileSync(p,'utf8')
const digest=bytes=>createHash('sha256').update(bytes).digest('hex')
const drawings=[
  ['首局','native/pc-16-9-first','桌面模拟画布','看中央棋局、剩余步数和一句话目标。'],
  ['动作','native/pc-16-9-response','桌面模拟画布','一次实按之后，查看操作位置和亮起范围。'],
  ['收尾','native/pc-16-9-settled','桌面模拟画布','动效结束后，检查目标、棋盘和剩余步数。'],
  ['第六关','native/mobile-16-9-stage-6','手机模拟画布','视图更密，两个粉钻在一次操作中同时改变。'],
  ['建议','browser/P1-suggestion','本机合作 · 操作方','等待方已经给了一次建议，标记不耗步也不抢回合。'],
  ['观战','browser/P3-late','本机对决 · 第三窗','中途加入可以看两队，但不能代替操作。'],
  ['退场','browser/P2-incomplete','本机对决 · 第二窗','原房主离开，接任者回到房间，本局不能跳到下一关。'],
]
export async function createShowcase(tide,grove,folder,rebuilt=false){
  checkReview()
  const stock=await checkedKit([tide,grove])
  const sets=[tide,grove].map(p=>readReport(resolve(p)))
  const parts=['README.md','families.md','assets.md','coverage.md','sources.md','one-line.md']
  const titles=['系统复盘','错误谱系与调查','资产清单和命令','覆盖与债务','会话与时间','一句话制作任务']
  const notes=Object.fromEntries([...parts,'history.json','measurements.json','batches.json','seed-sweep.tsv'].map(p=>
    [p,read(p==='one-line.md'?join(ui,'templates',p):join(dir,p))]))
  const chapters=parts.map((k,i)=>({title:titles[i],html:render(notes[k],parts)}))
  const batches=JSON.parse(notes['batches.json']),measurements=JSON.parse(notes['measurements.json'])
  const samples=batches.samples
  assert.equal(samples.length,4)
  assert.equal(new Set(samples.map(s=>s.kind+'/'+s.world)).size,4)
  for(const [i,s] of samples.entries()){
    const result=await portableGame(stock,s.prompt)
    assert.equal(result.fp,s.fp)
    assert.equal(digest(result.files['index.html']),s.webSha256)
    if(i<sets.length){
      assert.equal(sets[i].brief.prompt,s.prompt)
      assert.equal(sets[i].report.fp,s.fp)
      if(!rebuilt)assert.equal(s.run,sets[i].report.runId)
    }
  }
  const {images,manifest,sample}=referenceSet(folder,batches,sets,rebuilt)
  const frames=drawings.map(([title,f,origin,caption])=>({
    title,origin,caption,images:sets.map((_,i)=>sample(i,f)),
  }))
  for(const i of [0,1])for(const name of ['browser/P1-linked','native/mobile-16-9-result','native/pc-16-9-race'])sample(i,name)
  const reference={rebuilt,manifest}
  notes['frames.json']=JSON.stringify(reference,null,2)+'\n'
  notes['decisions.json']=JSON.stringify(choices(),null,2)+'\n'
  const data=JSON.stringify({stock,chapters,notes,frames,images,reference,batches,measurements,samples}).replace(/</g,'\\u003c')
  const app=buildSync({entryPoints:[join(root,'review-page/app.mjs')],write:false,platform:'browser',
      tsconfigRaw:'{}',bundle:true,minify:true,charset:'utf8',target:'es2022'}).outputFiles[0].text
  const html=read(join(root,'review-page/page.html')).replace('/*STYLES*/',()=>read(join(root,'review-page/style.css')))
    .replace('/*APP*/',()=>app.replace(/<\/script/gi,'<\\/script')).replace('__DATA__',()=>data)
  assert.equal(html.match(/<\/script>/g)?.length,2)
  return {html,notes,stock}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const {positionals,values}=parseArgs({allowPositionals:true,options:{
    reference:{type:'string'},rebuild:{type:'string'},rebuilt:{type:'boolean'},bundle:{type:'string'},
  }})
  let [tide,grove,output,archive]=positionals,folder=values.reference
  if(values.rebuild){
    assert(!positionals.length&&!folder&&!values.rebuilt,'--rebuild requires only a new directory')
    const generated=rebuild(values.rebuild,JSON.parse(read(join(dir,'batches.json'))).samples)
    folder=generated.folder
    tide=generated.games[0]
    grove=generated.games[1]
    output=join(folder,'index.html')
    archive=join(folder,'review-3.0.zip')
  }
  if(!output||!folder||positionals.length>4)
    throw Error('node tools/review-showcase.mjs --rebuild <new dir> | <sea> <forest> <new.html> [new.zip] --reference <captures> [--rebuilt]')
  const {html,notes,stock}=await createShowcase(tide,grove,folder,!!values.rebuild||!!values.rebuilt)
  writeFileSync(resolve(output),html,{flag:'wx'})
  if(archive)writeFileSync(resolve(archive),new Uint8Array(await textZip(notes).arrayBuffer()),{flag:'wx'})
  const portable=values.bundle||(values.rebuild&&join(folder,'game-studio-3.0.zip'))
  if(portable)await bundle(resolve(portable),html,notes,stock)
  console.log('Ready',output,'bytes',Buffer.byteLength(html),'sha256',digest(html))
}
