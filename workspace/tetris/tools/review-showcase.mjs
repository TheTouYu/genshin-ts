// @status: active (2026-12-25; assemble the review and generator entirely from local inputs)
import {buildSync} from 'esbuild'
import {readFileSync,writeFileSync} from 'node:fs'
import {join,resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
import {checkedKit} from '../../../frameworks/qxqy-ui/tooling/checked-kit.mjs'
import {portableGame,textZip} from '../../../frameworks/qxqy-ui/tooling/portable-game.mjs'
import {readReport} from '../../../frameworks/qxqy-ui/tooling/review-game.mjs'
import {render} from './review-page/reader.mjs'
import {checkReview} from './review-links.mjs'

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
export async function createShowcase(tide,grove){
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
    if(i<sets.length)assert.equal(s.run,sets[i].report.runId)
  }
  const frames=drawings.map(([title,f,origin,caption])=>({
    title,origin,caption,images:sets.map(({out,report})=>{
      const name=f+'.png',bytes=readFileSync(join(out,name))
      assert.equal(digest(bytes),report.files[name].sha256)
      return 'data:image/png;base64,'+bytes.toString('base64')
    }),
  }))
  const data=JSON.stringify({stock,chapters,notes,frames,batches,measurements,samples}).replace(/</g,'\\u003c')
  const app=buildSync({entryPoints:[join(root,'review-page/app.mjs')],write:false,platform:'browser',
      tsconfigRaw:'{}',bundle:true,minify:true,charset:'utf8',target:'es2022'}).outputFiles[0].text
  const html=read(join(root,'review-page/page.html')).replace('/*STYLES*/',()=>read(join(root,'review-page/style.css')))
    .replace('/*APP*/',()=>app.replace(/<\/script/gi,'<\\/script')).replace('__DATA__',()=>data)
  assert.equal(html.match(/<\/script>/g)?.length,2)
  return {html,notes,stock}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const [tide,grove,output,archive]=process.argv.slice(2)
  if(!output)throw Error('node tools/review-showcase.mjs <checked sea game> <checked forest game> <new.html> [new.zip]')
  const {html,notes}=await createShowcase(tide,grove)
  writeFileSync(resolve(output),html,{flag:'wx'})
  if(archive)writeFileSync(resolve(archive),new Uint8Array(await textZip(notes).arrayBuffer()),{flag:'wx'})
  console.log('Ready',output,'bytes',Buffer.byteLength(html),'sha256',digest(html))
}
