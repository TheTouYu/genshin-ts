// @status: active (2026-12-25; local one-line generation)
import test from 'node:test'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
import {existsSync,mkdtempSync,writeFileSync,readFileSync} from 'node:fs'
import {join,dirname,resolve} from 'node:path'
import {tmpdir} from 'node:os'
import {fileURLToPath} from 'node:url'
import {checkTarget,parseBrief,themeSource} from '../../frameworks/qxqy-ui/tooling/game-brief.mjs'

const root=resolve(dirname(fileURLToPath(import.meta.url)),'../..')
const script=join(root,'scripts/create-game.mjs')
const scene='做一款《夏夜初灯》，在月夜海港旋转航道点亮灯塔，支持合作。'
const other='在暮色森林里用十字翻灯唤醒花朵，单人或组队。'
test('distinct board families, deterministic seed and local instructions',()=>{
  const one=parseBrief(scene),two=parseBrief(other)
  assert.deepEqual(one,parseBrief(scene))
  assert.deepEqual([one.kind,one.world,one.title],['route','sea','夏夜初灯'])
  assert.deepEqual([two.kind,two.world],['flip','forest'])
  assert.match(themeSource(one),/kind='route'/)
  assert.match(themeSource(two),/kind='flip'/)
  assert.match(parseBrief('在海边翻灯').world,/sea/)
  assert.equal(parseBrief('在森林中接通光路').world,'forest')
  assert.equal(parseBrief('在森林旋转航道').world,'forest')
})
test('declines unimplemented mechanics, contradictory modes and unsafe title inputs',()=>{
  for(const s of ['','给我做跑酷','在海港旋转航道，再加上射击','翻灯同时也要连通管道',
    '仅限单人，森林翻灯','做《<img>》航道游戏',"做《a'b》翻灯", '十字翻灯\nabc',
    '航道《名字','《两个》《标题》翻灯','森林与海港翻灯','异机十字翻灯','只要单人航道'])
    assert.throws(()=>parseBrief(s),s)
})
test('fresh output required, no writes on dry run or rejection',()=>{
  const temp=mkdtempSync(join(tmpdir(),'qxqy-brief-')),dir=join(temp,'new game')
  const run=(d,s)=>spawnSync(process.execPath,[script,s,'--dir',d,'--dry-run','--no-git'],
    {encoding:'utf8',windowsHide:true,cwd:temp})
  assert.throws(()=>checkTarget(root,join(root,'workspace','some-nonexistent-game')))
  const p=run(dir,scene)
  assert.equal(p.status,0,p.stderr)
  assert.equal(JSON.parse(p.stdout).brief.title,'夏夜初灯')
  assert.equal(JSON.parse(p.stdout).skills,19)
  assert(!existsSync(dir))
  const sentinel=join(temp,'existing-file')
  writeFileSync(sentinel,'before')
  for(const d of [temp,sentinel])assert.notEqual(run(d,other).status,0)
  assert.equal(readFileSync(sentinel,'utf8'),'before')
  assert.notEqual(run(dir,'做一款跑酷').status,0)
  assert(!existsSync(dir))
})
