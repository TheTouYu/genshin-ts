import {test} from 'node:test'
import assert from 'node:assert/strict'
import {mkdtempSync,mkdirSync,writeFileSync,readFileSync,cpSync} from 'node:fs'
import {join} from 'node:path'
import {tmpdir} from 'node:os'
import {fileURLToPath} from 'node:url'
import {parseBrief,themeSource} from '../tooling/game-brief.mjs'
import {moduleFingerprint} from '../tooling/buildtag.mjs'
import {portableGame,textZip} from '../tooling/portable-game.mjs'
import {packWeb} from '../tooling/pack-web.mjs'

const read=p=>readFileSync(p,'utf8')
const prompt=['做一款《风铃海》，在海边旋转光路，支持多人。','做一款《萤与鹿》，在森林用十字翻灯。']
function fake(s){
  const {title,world,kind,seed}=parseBrief(s)
  const src=themeSource({title,world,kind,seed})
  return {world,fp:'00000000',title,files:{
    'index.html':'<meta name="lua-fp" content="00000000"><title>'+title+'</title><canvas aria-label="'+title+'，按键"></canvas>\n'+src,
    'room.cjs':src,'lua/game/theme.lua':src,'lua/main.lua':'-- same everywhere'}}
}
test('same sentence is portable, only a checked literal title can enter code',async()=>{
  const stock={sea:fake(prompt[0]),forest:fake(prompt[1])}
  const before=JSON.stringify(stock)
  for(const s of [...prompt,'《叶子》在森林旋转航道','海上十字翻灯','《夜灯》森林十字翻灯 <b>标记</b>']){
    const {brief,files,fp}=await portableGame(stock,s)
    assert.deepEqual(brief,parseBrief(s))
    assert.equal(files['room.cjs'],themeSource(brief))
    assert(!files['index.html'].includes('<b>'))
    const dir=mkdtempSync(join(tmpdir(),'game-fp-'))
    mkdirSync(join(dir,'lua/game'),{recursive:true})
    for(const name of ['lua/main.lua','lua/game/theme.lua'])writeFileSync(join(dir,name),files[name])
    assert.equal(moduleFingerprint(dir).fp,fp)
    const buf=Buffer.from(await textZip(files).arrayBuffer())
    assert.equal(buf.readUInt32LE(buf.length-22),0x06054b50)
    assert.equal(buf.readUInt16LE(buf.length-12),Object.keys(files).length)
  }
  assert.equal(JSON.stringify(stock),before)
  await assert.rejects(()=>portableGame(stock,'《<img>》海上翻灯'))
  await assert.rejects(()=>portableGame(stock,'做一款太空射击'))
  stock.sea.files['room.cjs']+='extra\n'+stock.sea.files['lua/game/theme.lua']
  await assert.rejects(()=>portableGame(stock,prompt[0]),/底版/)
})
test('the export does not accept absolute or parent paths',()=>{
  for(const key of ['../out','C:config','test/test/..','./a','/a','dir\\x','a/.','file.'])
    assert.throws(()=>textZip({[key]:'demo'}))
})
test('parent TypeScript defaults cannot change a packed HTML or room',()=>{
  const dir=mkdtempSync(join(tmpdir(),'game-parent-')),game=join(dir,'local')
  const ui=fileURLToPath(new URL('../',import.meta.url))
  cpSync(join(ui,'templates/2d-ui'),game,{recursive:true})
  writeFileSync(join(game,'lua/game/art.lua'),read(join(ui,'art/sea.lua')))
  const render=alwaysStrict=>{
    writeFileSync(join(dir,'tsconfig.json'),JSON.stringify({compilerOptions:{alwaysStrict}}))
    const {html,server}=packWeb(game)
    return [read(html),read(server)]
  }
  const [a,b]=render(false),[c,d]=render(true)
  assert(a===c&&b===d)
})
