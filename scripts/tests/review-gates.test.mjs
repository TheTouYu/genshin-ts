// @status: active (2026-12-25; ensure scoped reviews fail closed)
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import {test} from 'node:test'

const cwd=fileURLToPath(new URL('../../',import.meta.url))
function check(...ids){
  const result=spawnSync(process.execPath,
    ['scripts/py.mjs','tools/failure-ledger','check','--audit-inject','--ids',...ids],
    {cwd,windowsHide:true,encoding:'utf8'})
  if(result.error)throw result.error
  return result
}
test('the scoped audit requires every selected id once and refuses to silently narrow it',()=>{
  const a='F-20261225-102',b='F-20261225-104'
  const p=check(a,b)
  assert.equal(p.status,0,p.stderr)
  assert.match(p.stdout,/prevented=2 real=2 fake=0 missing=0 verdict=PASS/)
  for(const args of [[],[a,'unknown'],[a,a],[b,'--fast']])
    assert.equal(check(...args).status,2)
})
