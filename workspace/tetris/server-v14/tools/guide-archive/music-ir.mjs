// Extend only the unused "not guide read/write" execution pin of relay B.
// Source of truth for both Lua selection and the server allowlist is one table.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

function playlist(){
  const source=readFileSync(new URL('../../../lua/tetris/music_catalog.lua',import.meta.url),'utf8')
  const rows=[], ids=new Set()
  for(const line of source.split(/\r?\n/)){
    const row=line.trim()
    if(!row||row.startsWith('--')||row==='return {'||row==='}')continue
    const m=/^\{\s*id\s*=\s*(\d+)\s*,\s*title\s*=\s*'[^']+'\s*,\s*ms\s*=\s*(\d+)\s*\},?$/.exec(row)
    assert(m,'unrecognized music_catalog.lua row: '+row)
    const id=Number(m[1]),ms=Number(m[2])
    assert(id>0&&id<=0x7fffffff&&!ids.has(id)&&ms>0&&ms<=0x7fffffff,'invalid or duplicate track '+id)
    rows.push({id,ms})
    ids.add(id)
  }
  assert(rows.length>0,'empty playlist')
  return rows
}

export function addMusic(ir){
  const original=new Map(ir.nodes.map(n=>[n.id,n]))
  const node=id=>original.get(id)
  assert.equal(ir.graph.id,1073741826,'expected the v14 relay')
  assert.equal(ir.nodes.length,397)
  assert.equal(original.size,397)
  assert.equal(Math.max(...original.keys()),397)
  assert.equal(node(1).type,'monitor_signal')
  assert.equal(node(1).args[0].value,'tetris_mp_msg')
  assert.equal(node(6).type,'logical_and_operation')
  assert.equal(node(9).type,'query_entity_by_guid')
  assert.equal(node(10).type,'query_if_entity_is_on_the_field')
  assert.equal(node(397).type,'double_branch')
  assert.equal(node(397).args[0].value.node_id,351)
  assert.deepEqual(node(397).next,[{node_id:396,source_index:0}])
  const tracks=playlist()
  assert(ir.nodes.length+9+6*tracks.length<=2000,'B relay would exceed the graph budget')
  const literal=(type,value)=>({type,value})
  const int=v=>literal('int',v),float=v=>literal('float',v),bool=v=>literal('bool',v)
  const pin=(node_id,index=0,type='bool')=>literal('conn',{node_id,index,type})
  const from=pin(9,0,'entity')
  const add=(type,args,next)=>{
    const id=ir.nodes.length+1
    ir.nodes.push({id,type,args,...(next?{next}:{})})
    return id
  }
  const branch=(test,yes,no)=>add('double_branch',[pin(test)],
    [yes,no].flatMap((node_id,source_index)=>node_id?[{node_id,source_index}]:[]))
  const matches=(index,value)=>add('equal',[pin(1,index,'int'),int(value)])
  const pair=(id,ms)=>add('logical_and_operation',[pin(matches(6,id)),pin(matches(7,ms))])
  const resume=enabled=>add('start_pause_player_background_music',[from,bool(enabled)])
  let next
  // Each branch owns its effect chain. Nothing from an unchecked packet
  // becomes an asset ID, duration or volume on a player music node.
  for(const {id,ms} of tracks.reverse()){
    const play=add('modify_player_background_music',[
      from,int(id),float(0),float(ms/1000),int(60),bool(false),float(0),float(1),bool(true)
    ],[resume(true)])
    next=branch(pair(id,ms),play,next)
  }
  const select=branch(pair(0,0),resume(false),next)
  // Guard by kind, then seat, then field presence, before resolving playback.
  const entry=branch(matches(5,57),branch(6,branch(10,select)))
  node(397).next.push({node_id:entry,source_index:1})
  return ir
}
