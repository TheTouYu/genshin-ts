#!/usr/bin/env node
// node qxqy/music-ir.test.mjs .scratch/release1016-wall-637e/run.json
// Evaluate the music branch on plain export IR. This is not a GIL readback
// and does not claim that the device has played a particular audio asset.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {addMusic} from '../server-v14/tools/guide-archive/music-ir.mjs'

const input=JSON.parse(readFileSync(process.argv[2]||'.scratch/release1016-wall-637e/run.json','utf8'))
const ir=Array.isArray(input)?input[0]:input
const tracks=Array.from(readFileSync(new URL('../lua/tetris/music_catalog.lua',import.meta.url),'utf8')
  .matchAll(/^\s*\{\s*id\s*=\s*(\d+),.*\bms\s*=\s*(\d+)/gm),m=>[Number(m[1]),Number(m[2])])
assert(tracks.length)
const n=397
if(ir.nodes.length===n){
  const before=structuredClone(ir)
  assert.equal(addMusic(ir),ir)
  before.nodes.find(node=>node.id===n).next.push({node_id:ir.nodes.length,source_index:1})
  assert.deepEqual({...ir,nodes:ir.nodes.slice(0,n)},before,'existing relay changed')
}
assert.equal(ir.nodes.length,n+13+8*tracks.length)
assert.throws(()=>addMusic(ir),'duplicate registration must fail')
const nodes=new Map(ir.nodes.map(node=>[node.id,node]))
assert.equal(nodes.size,ir.nodes.length)
const seen=new Set()
let cases=0
function run(pid,kind,id,ms,offset=0){
  cases++
  const args=[null,null,null,pid,1,kind,id,ms,offset,0,0,0,0]
  const calls=[]
  const value=arg=>{
    if(arg.type!=='conn')return arg.value
    const {node_id,index}=arg.value
    if(node_id===1)return args[index]
    assert.equal(index,0)
    const node=nodes.get(node_id)
    seen.add(node_id)
    const inputs=node.args.map(value),[a,b]=inputs
    switch(node.type){
      case 'equal':return a===b
      case 'greater_than':return a>b
      case 'greater_than_or_equal_to':return a>=b
      case 'less_than':return a<b
      case 'assembly_list':return inputs
      case 'get_corresponding_value_from_list':assert(b>=0 && b<a.length);return a[b]
      case 'less_than_or_equal_to':return a<=b
      case 'logical_and_operation':return a&&b
      case 'logical_or_operation':return a||b
      case 'get_player_guid_by_player_id':
        assert(a>0&&a<=16,'queried an invalid player')
        return 100+a
      case 'query_entity_by_guid':return a+1000
      case 'query_if_entity_is_on_the_field':return [1101,1105,1116].includes(a)
      default:assert.fail(node.type)
    }
  }
  const visited=new Set()
  let pc=n
  while(pc){
    if(pc===396){assert([55,56].includes(kind));break}
    assert(!visited.has(pc),'cycle through '+pc)
    visited.add(pc)
    seen.add(pc)
    const node=nodes.get(pc),a=node.args.map(value)
    if(node.type==='double_branch'){
      const next=node.next.filter(edge=>edge.source_index===(a[0]?0:1))
      assert(next.length<=1)
      pc=next[0]?.node_id
    }else{
      assert(['modify_player_background_music','start_pause_player_background_music'].includes(node.type))
      calls.push([node.type,...a])
      assert((node.next?.length||0)<=1)
      pc=node.next?.[0]
    }
  }
  if(kind===55||kind===56)assert.equal(pc,396)
  return calls
}
for(const pid of [-1,0,1,2,5,16,17]){
  const on=[1,5,16].includes(pid),entity=1100+pid
  const enabled=flag=>['start_pause_player_background_music',entity,flag]
  assert.deepEqual(run(pid,57,0,0),on?[enabled(false)]:[])
  for(const [id,ms] of tracks){
    for(let step=0;step*5000<ms;step++)assert.deepEqual(run(pid,57,id,ms,step),on?[
      ['modify_player_background_music',entity,id,step*5,ms/1000,60,false,0,1,true],
      enabled(true)
    ]:[])
    for(const invalid of [-1,Math.ceil(ms/5000),63,2147483647])assert.deepEqual(run(pid,57,id,ms,invalid),[])
    for(const invalid of new Set([-1,0,ms-1,ms+1,2147483647,...tracks.map(t=>t[1])])){
      if(invalid!==ms)assert.deepEqual(run(pid,57,id,invalid),[])
    }
    for(const invalid of [-1,0,2147483647])assert.deepEqual(run(pid,57,invalid,ms),[])
  }
}
for(let kind=0;kind<=80;kind++){
  if(kind!==57)assert.deepEqual(run(5,kind,...tracks[0]),[])
}
for(let i=n+1;i<=ir.nodes.length;i++)assert(seen.has(i),'unreachable new node '+i)
console.log('music IR PASS |',cases,'requests |',tracks.length,'tracks |',ir.nodes.length-n,'new nodes reached')
