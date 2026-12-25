// @status: active (2026-12-25; controlled drift, no writes)
import test from 'node:test'
import assert from 'node:assert/strict'
import {checkShared,modules} from '../tooling/check-shared.mjs'

test('whole inventory matches its current reference',()=>{
  assert.equal(checkShared(),7)
})
test('each module detects a one-byte difference or a missing copy',()=>{
  for(const name of modules){
    const copy=path=>path.includes('qxqy_ui')&&path.endsWith(name+'.lua')
    assert.throws(()=>checkShared(path=>Buffer.from(copy(path)?'a\n':'a')),new RegExp('DRIFT '+name))
    assert.throws(()=>checkShared(path=>{
      if(copy(path))throw Error('missing')
      return Buffer.from('a')
    }),new RegExp(name+' missing'))
  }
})
