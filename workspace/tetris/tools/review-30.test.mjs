import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {test} from 'node:test'
import {history,summarize} from './review-30.mjs'

test('cross-turn figures preserve omitted, overlapping and aborted work',()=>{
  const source=()=>JSON.parse(readFileSync(new URL('../docs/review-3.0/history.json',import.meta.url)))
  const raw=source(),h=history(raw)
  assert.equal(h.compactionOnlyMs,4843970)
  assert.equal(h.machineDuringCompactionMs,2275242)
  raw.results[0].afterFirstComplete=0
  assert.throws(()=>history(raw),/afterFirstComplete/)
  const overlap=source()
  overlap.total.remainingMs=0
  assert.throws(()=>history(overlap),/impossible compaction overlap/)
  const duplicate=source()
  duplicate.results[0]=duplicate.results[1]
  assert.throws(()=>history(duplicate))
})

test('a complete sweep retains sensitivity to clock changes and refuses missing controls',()=>{
  const p0=[]
  for(let i=1;i<=12;i++)for(const k of ['plain','ice','roots','team','stripped','timed']){
    const wait=i===2&&k==='timed'
    p0.push([i,k,'loss',wait?9:12,0,0,0,0,0].join('\t'))
  }
  const lessons=Array.from({length:10},(_,k)=>[k+1,'teaching','win',1,1,...Array(5).fill('play/0')].join('\t'))
  const swing=[1,2,3,4,5].map(i=>'blade/hit w='+i).join('\n')+'\nPASS reach, misses'
  const check=(rows,school=lessons,weapons=swing)=>summarize(rows.join('\n'),school.join('\n'),weapons)
  assert.deepEqual(check(p0).agreement.clockSensitiveSeeds,[2])
  assert.throws(()=>check(p0.slice(1)))
  assert.throws(()=>check([...p0.slice(1),p0[6]]),/seeds/)
  assert.throws(()=>check(p0,lessons.slice(1)))
  assert.throws(()=>check(p0,lessons,swing.replace('w=4','w=1')))
})
