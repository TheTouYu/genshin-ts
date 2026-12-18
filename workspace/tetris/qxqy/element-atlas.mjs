// One self-contained review file. Each chapter is tied to the actual playtest build.
// Source is one directory per --quick --suite=<name> with quick.json and its PNGs.
import assert from 'node:assert/strict'
import {existsSync,readFileSync,writeFileSync} from 'node:fs'
import {resolve,extname} from 'node:path'
import {pathToFileURL} from 'node:url'

const args=process.argv.slice(2)
if(args.length<1 || args.length>3)throw Error('element-atlas.mjs <runs-dir> [output.html] [story.json]  or  --list')
const input=args[2]?pathToFileURL(resolve(args[2])):new URL('./element-atlas-v1000.json',import.meta.url)
const json=file=>JSON.parse(readFileSync(file,'utf8'))
const story=json(input)
const viewsOfPair=['出手方','对手','观战']
const files=new Map(),reports=new Map(),assets=[]
const suites=new Set(story.chapters.flatMap(c=>c.steps.map(([,file])=>file.split('/')[0])))
if(args[0]==='--list'){
  for(const suite of suites)console.log(suite)
  process.exit(0)
}
const output=resolve(args[1]||'playtest.html')
assert.equal(extname(output),'.html')
function picture(path,view,role){
  const [suite,frame]=path.split('/')
  assert(/^[a-z]+$/.test(suite)&&/^[a-z0-9-]+$/.test(frame),path)
  if(!reports.has(suite)){
    const report=json(resolve(args[0],suite,'quick.json'))
    assert.equal(report.fp,story.fp,suite+' belongs to a different build')
    reports.set(suite,report)
  }
  const file=frame+'-16-9.png'
  const entry=reports.get(suite).pictures.find(s=>s.file===file)
  assert(entry,path)
  assert.equal(entry.fp,story.fp,path)
  assert.deepEqual(entry.clipped,[],path)
  if(view!=null)assert.equal(entry.id,view,path)
  if(!files.has(path)){
    const raw=readFileSync(resolve(args[0],suite,file))
    assert(raw.length>3000&&raw.subarray(0,8).toString('hex')==='89504e470d0a1a0a',file)
    const w=raw.readUInt32BE(16),h=raw.readUInt32BE(20)
    assert(w>0&&h>0&&w*9===h*16,file)
    const id=assets.push('data:image/png;base64,'+raw.toString('base64'))-1
    const canvas=(file.includes('-pc-')?'PC':'手机')+' · '+w+' × '+h
    files.set(path,{id,canvas,source:suite+' / '+file})
  }
  return {...files.get(path),role}
}
function step([label,pattern,title,note,role]){
  // '*' has P5 on PC. '!' switches the device pair at the end-of-match fixture.
  const many=/[*!]$/.test(pattern)
  const roles=role?role.split('|'):many?viewsOfPair:['出手方']
  const suffixes=pattern.endsWith('!')?['5-mobile','1-pc','8-mobile']:['5-pc','1-mobile','8-mobile']
  assert.equal(roles.length,many?3:1)
  const views=roles.map((name,i)=>many
    ?picture(pattern.slice(0,-1)+suffixes[i],[5,1,8][i],name)
    :picture(pattern,null,name))
  return {label,title,note,views}
}
const chapters=story.chapters.map(ch=>({...ch,steps:ch.steps.map(step)}))
const inventory=resolve(args[0],'inventory.json')
const build=existsSync(inventory)?json(inventory):story
assert.equal(build.fp,story.fp,'the suite directory belongs to a different build')
const data={chapters,assets,version:build.tag,fp:story.fp}
const template=readFileSync(new URL('./element-atlas.html',import.meta.url),'utf8')
assert.equal(template.split('__HERE__').length,2)
const html=template.replace('__HERE__',()=>JSON.stringify(data).replace(/</g,'\\u003c'))
writeFileSync(output,html,{flag:'wx'})
console.log(output,chapters.length,'chapters',chapters.reduce((n,c)=>n+c.steps.length,0),'steps',
  assets.length,'shots',Buffer.byteLength(html),build.tag,story.fp)
