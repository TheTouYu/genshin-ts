import {test} from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {coverage} from './review-links.mjs'

test('an omitted source, retrospective or replay cannot disappear behind an unchanged row count',()=>{
  const file=p=>readFileSync(new URL('../docs/review-3.0/'+p,import.meta.url),'utf8')
  const orig={sources:file('sources.md'),assets:file('assets.md'),coverage:file('coverage.md'),
    inventory:JSON.parse(file('measurements.json')).inventory,batches:JSON.parse(file('batches.json'))}
  assert.deepEqual(coverage(orig),{roots:11,retros:15,topics:13,suites:37})
  for(const [key,search,replacement] of [['sources','| S02 ','| S01 '],['coverage','| S10 ','| S11 '],
    ['coverage','v2-feedback-retro.md','v2-feedback.md'],['assets','multi、together','multi、multi']]){
    assert.throws(()=>coverage({...orig,[key]:orig[key].replace(search,replacement)}))
  }
})
