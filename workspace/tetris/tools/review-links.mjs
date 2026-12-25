// Frozen 3.0 review, independent of later changes to versions and replay groups.
import assert from 'node:assert/strict'
import {readFileSync,existsSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {dirname,resolve,relative,sep} from 'node:path'
import {fileURLToPath} from 'node:url'

const repo=fileURLToPath(new URL('../../../',import.meta.url))
const project='workspace/tetris/'
const base=project+'docs/review-3.0/'
const pages=['README','sources','families','assets','coverage'].map(n=>base+n+'.md')
const ids=text=>[...text.matchAll(/^\| (S\d\d) /gm)].map(m=>m[1])
export function coverage({sources,coverage,assets,inventory,batches}){
  const expected=Array.from({length:11},(_,i)=>'S'+String(i+1).padStart(2,'0'))
  const sections=sources.split('## 执行成本与缺口')
  assert.equal(sections.length,2)
  for(const index of [...sections,coverage])assert.deepEqual(ids(index).sort(),expected,'11 conversations')
  const prior=coverage.split('## 十五份旧复盘')[1]
  const old=[...prior.matchAll(/\]\(\.\.\/([^/)]*retro[^/)]*\.md)\)/g)].map(m=>'docs/'+m[1]).sort()
  assert.deepEqual(old,[...inventory.retros].sort(),'prior retrospective coverage')
  const groups=assets.split('## 盘点口径')[0].split('\n').filter(line=>/^\| [a-z]+ \| /.test(line))
  assert.equal(groups.length,13)
  const suites=groups.flatMap(line=>line.split('|')[3].trim().split('、')).sort()
  assert.deepEqual(suites,batches.full.byName.map(r=>r.suite).sort(),'archived replay list')
  return {roots:expected.length,retros:old.length,topics:groups.length,suites:suites.length}
}
export function checkReview(){
  const texts=new Map(pages.map(p=>[p,readFileSync(resolve(repo,p),'utf8')]))
  const links=new Set(pages)
  for(const [source,text] of texts){
    for(const [,href] of text.matchAll(/\]\(([^)]+)\)/g)){
      if(/^(?:https?:|#)/.test(href))continue
      const local=resolve(dirname(resolve(repo,source)),href.split('#')[0])
      const name=relative(repo,local).split(sep).join('/')
      assert(name&&!name.startsWith('../')&&!name.includes(':')&&!name.split('/').some(x=>['.scratch','.gsts','.git'].includes(x)),href)
      assert(existsSync(local),source+' missing '+name)
      links.add(name)
    }
  }
  const tracked=new Set(execFileSync('git',['ls-files','--cached','-z','--',...links],{
    cwd:repo,encoding:'utf8',maxBuffer:32*1024*1024}).split('\0').filter(Boolean))
  for(const link of links)assert(tracked.has(link)||[...tracked].some(p=>p.startsWith(link+'/')),'untracked '+link)
  const doc=n=>texts.get(base+n+'.md')
  const json=n=>JSON.parse(readFileSync(resolve(repo,base+n+'.json'),'utf8'))
  return {links:links.size,...coverage({sources:doc('sources'),coverage:doc('coverage'),assets:doc('assets'),
    inventory:json('measurements').inventory,batches:json('batches')})}
}
