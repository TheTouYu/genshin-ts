// node tools/music/test.mjs [--live]   Local data is isolated even on a running workstation.
import assert from 'node:assert/strict'
import { once } from 'node:events'
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { createPicker, currentList } from './server.mjs'
import { decode } from './audio.mjs'
import tracks from './tracks.json' with {type:'json'}

const live = process.argv.includes('--live')
const data = mkdtempSync(join(tmpdir(),'music-test-'))
if (!live) {
  // Synthetic stereo frame (4 samples/channel), including opposite gradients.
  const file = Buffer.alloc(120)
  file.write('AKPK')
  for (const [offset,n] of [[4,44],[28,1],[32,tracks[0].wem],[36,1],[40,56],[44,52],
    [56,48],[68,16],[76,48000],[92,12]]) file.writeUInt32LE(n,offset)
  for (const [offset,tag] of [[52,'RIFF'],[60,'WAVEfmt '],[88,'data']]) file.write(tag,offset)
  for (const [offset,n] of [[72,0x8311],[74,2],[84,12],[86,4]]) file.writeUInt16LE(n,offset)
  file.set([0,0,1,0,1,0x98,0,0,255,255,1,0x67],96)
  const pcm = decode({align:12,stride:6,frameBytes:16,channels:2},file.subarray(96,108))
  assert.deepEqual([...new Int16Array(pcm.buffer,pcm.byteOffset,8)], [0,0,1,-1,3,-3,6,-6])
  writeFileSync(join(data,'BeydMusic0.pck'),file)
}
const {server,health} = await createPicker({data, ...(!live && {game:data,forge:data})})
server.listen(0,'127.0.0.1')
await once(server,'listening')
try {
  const base = 'http://127.0.0.1:' + server.address().port
  const get = (path,opts) => fetch(base + path,opts)
  const post = (path,body) => get(path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)})
  const {state,library,current} = await (await get('/state')).json()
  assert.equal(library.length,tracks.length)
  assert.deepEqual(current,currentList())
  assert.equal((await get('/choice.json')).status,404)
  assert.equal((await get('/state',{headers:{Origin:'http://elsewhere.test'}})).status,403)
  assert.equal((await get('/music/1.wav')).status,404)
  assert.equal((await get('/local/profiles.json')).status,404)
  const profile = {name:'开场',id:'opening',tracks:[10001,10002]}
  const draft = {...state,active:profile.id,profiles:[...state.profiles,profile],favorites:[10003]}
  for (const ids of [[10001,10001],[99999],['10002']]) {
    assert.equal((await post('/save',{...draft,profiles:[{...profile,tracks:ids}]})).status,400)
  }
  const pending = await Promise.all([post('/save',draft),post('/save',draft)])
  assert.deepEqual(pending.map(r => r.status).sort(),[200,409])
  assert.equal((await post('/submit',{revision:0})).status,409)
  const chosen = await (await post('/submit',{revision:1})).json()
  assert.deepEqual(chosen.tracks.map(t => t.id),profile.tracks)
  assert.equal(chosen.tracks[0].ms,71000)
  assert.equal((await post('/save',{...state,revision:1})).status,200)
  assert.deepEqual(JSON.parse(readFileSync(join(data,'choice.json'),'utf8')),chosen)
  assert.deepEqual((await (await get('/state')).json()).state.profiles,state.profiles)
  console.log('PASS profiles, concurrent saves, stale submit, snapshot isolation, IDs and duration')
  if (live) {
    assert.equal(health.available,tracks.length)
    assert.deepEqual(health.issues,[])
    const probe = async (id,range,status = 206) => {
      const response = await get('/music/' + id + '.wav',{headers:{range:'bytes=' + range}})
      assert.equal(response.status,status)
      return Buffer.from(await response.arrayBuffer())
    }
    const results = []
    for (const {id,ms} of tracks) {
      const head = await probe(id,'0-43')
      assert.equal(head.toString('ascii',0,4),'RIFF')
      assert.equal(head.toString('ascii',8,12),'WAVE')
      const rate = head.readUInt32LE(28), bytes = head.readUInt32LE(40)
      assert.equal(Math.floor(bytes/rate)*1000,ms)
      const pos = 44 + Math.floor(bytes/8)*4
      const mid = await probe(id,pos + '-' + (pos + 65535))
      assert.equal(mid.length,65536)
      const peak = new Int16Array(mid.buffer,mid.byteOffset,mid.length/2).reduce((max,n) => Math.max(max,Math.abs(n)),0)
      results.push({id,ms,peak})
    }
    assert.deepEqual(results.filter(row => !row.peak),[])
    const a = await probe(10001,'0-199999')
    assert.deepEqual(a.subarray(51971,117026),await probe(10001,'51971-117025'))
    assert.equal((await probe(10001,'-103')).length,103)
    await probe(10001,'999999999-',416)
    writeFileSync(join(data,'tracks.json'),JSON.stringify(results))
    console.log('PASS',health.available,'WAV headers, non-silent midpoints and unaligned ranges',data)
  } else {
    assert.equal(health.packages,1)
    assert.equal(health.available,0)
    assert.ok(health.issues.includes('时长不符 #10001'))
    console.log('PASS synthetic stereo PTADPCM and stale-index rejection')
  }
} finally { server.close() }
