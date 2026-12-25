// @status: active (2026-12-25; prepare a self-contained local starter from two verified projects)
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {resolve,join} from 'node:path'
import {readReport,transfer} from './review-game.mjs'
import {parseBrief,themeSource} from './game-brief.mjs'
import {portableGame} from './portable-game.mjs'
import {TOOLING_DIR} from './paths.mjs'

const list=[
  'brief.json','build.config.mjs','lua/main.lua',
  ...['app','art','room','rules','theme','view'].map(p=>'lua/game/'+p+'.lua'),
  ...['cues','platform','render','view_layers'].map(p=>'lua/ui/'+p+'.lua'),
  ...['decisions.lua','play.lua','room.mjs'].map(p=>'tests/'+p),
  ...['client.lua','authority.lua','index.html','session.mjs','host.mjs','game.mjs','cues.mjs','bridge.mjs'].map(p=>'web/'+p)
]
export async function checkedKit(projects){
  const builds=projects.map(p=>readReport(resolve(p)))
  transfer(builds)
  const stock={}
  assert.equal(builds.length,2)
  for(const {dir,brief,report} of builds){
    const {world,title}=brief
    assert(!stock[world])
    assert.deepEqual(parseBrief(brief.prompt),brief)
    assert.deepEqual(Object.keys(report.inputs.project).sort(),[...list].sort())
    const files={}
    const read=p=>{
      const raw=readFileSync(join(dir,p)),src=raw.toString('utf8')
      assert(Buffer.from(src).equals(raw),'Text-only export '+p)
      return src
    }
    for(const f of [...list,'index.html','room.cjs','play-room.cmd'])files[f]=read(f)
    assert.equal(files['lua/game/theme.lua'],themeSource(brief))
    files['docs/PLAYTEST.md']=readFileSync(join(TOOLING_DIR,'../templates/2d-ui/docs/PLAYTEST.md'),'utf8')
    const fp=report.fp
    stock[world]={title,world,fp,files}
    // Publishing the same sentence must reproduce the exact checked outputs.
    const copy=await portableGame(stock,brief.prompt)
    assert.equal(copy.fp,fp)
    assert.deepEqual(copy.files,{...files,'README.md':copy.files['README.md']})
  }
  for(const f of list)if(!['brief.json','lua/game/art.lua','lua/game/theme.lua'].includes(f)){
    assert.equal(stock.sea.files[f],stock.forest.files[f],'mismatched base '+f)
  }
  return stock
}
