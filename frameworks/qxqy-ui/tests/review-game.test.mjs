// @status: active (2026-12-25; protection against carry-over between builds)
import {test} from 'node:test'
import assert from 'node:assert/strict'
import {mkdtempSync,mkdirSync,writeFileSync,appendFileSync} from 'node:fs'
import {join} from 'node:path'
import {tmpdir} from 'node:os'
import {inputs,seal,readReport,transfer} from '../tooling/review-game.mjs'
import {moduleFingerprint} from '../tooling/buildtag.mjs'

function sample(kind='route',world='sea'){
  return {brief:{kind,world},report:{native:{},checks:{decisions:[{kind,solved:6,intro:2,changed:4,linkOffWins:0}]}}}
}
test('two themes alone, two mechanics alone, a fast run or a vacuous mechanic cannot graduate',()=>{
  const first=sample(),other=sample('flip','forest')
  assert.equal(transfer([first,other]).playerReview,false)
  assert.throws(()=>transfer([first,sample('route','forest')]),/different rules/)
  assert.throws(()=>transfer([first,sample('flip','sea')]),/different rules/)
  other.report.native=false
  assert.throws(()=>transfer([first,other]),/fully checked/)
  const vacuous=sample('flip','forest')
  Object.assign(vacuous.report.checks.decisions[0],{changed:0,linkOffWins:4})
  assert.throws(()=>transfer([first,vacuous]),/counterexample/)
})

test('reject a stale web client, test, package, log, edited summary or later interrupted attempt',()=>{
  const dir=mkdtempSync(join(tmpdir(),'game-evidence-'))
  for(const name of ['lua','tests','web','evidence'])mkdirSync(join(dir,name))
  const files=['lua/main.lua','web/index.html','tests/play.lua','build.config.mjs','index.html','room.cjs','play-room.cmd']
  for(const file of files)writeFileSync(join(dir,file),'-- test\n')
  const {fp}=moduleFingerprint(dir),runId=fp+'-1234567890123'
  const out=join(dir,'evidence',runId)
  mkdirSync(out)
  const checks={logic:'PASS logic',room:'PASS room'}
  for(const [n,t] of Object.entries(checks))writeFileSync(join(out,n+'.log'),t)
  seal(dir,{schema:2,fp,runId,inputs:inputs(dir),checks,native:false,device:false})
  assert.equal(readReport(dir).report.native,false)
  for(const path of ['web/index.html','tests/play.lua','index.html','room.cjs']){
    appendFileSync(join(dir,path),'x')
    assert.equal(moduleFingerprint(dir).fp,fp)
    assert.throws(()=>readReport(dir),/Stale/)
    writeFileSync(join(dir,path),'-- test\n')
  }
  appendFileSync(join(out,'room.log'),'x')
  assert.throws(()=>readReport(dir),/Stale evidence/)
  appendFileSync(join(out,'result.json'),' ')
  assert.throws(()=>readReport(dir),/result changed/)
  mkdirSync(join(dir,'evidence','1234abcd-1234567890124'))
  assert.throws(()=>readReport(dir),/1234abcd-1234567890124/)
})
