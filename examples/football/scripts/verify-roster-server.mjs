// @status: active (2026-11-30; execute candidate server graphs through real player roster)
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {executeGraph} from './server-graph-runner.mjs'
const dir=process.argv[2]??'examples/football/evidence/coop-20261129'
const read=name=>JSON.parse(readFileSync(dir+'/candidate-'+name+'.json')).graph
const listen=read('listen'),force=read('force'),panel=read('panel')
const C=1082130445,B=1077936163
function world(){
 const w={self:C,players:[11,55],vars:new Map(),characters:new Map([[11,[111]],[55,[155]]]),devices:new Map([[11,5802],[55,5800]]),positions:new Map([[C,[0,-3,0]],[111,[0,0,0]],[155,[0,0,0]]]),writes:[],replies:[],timers:[],prints:[]}
 w.vars.set(C,{fb_player1_e:0,fb_player2_e:0,fbc_e:0,fb_char2_e:0,fb_follow_char:0})
 w.vars.set(B,{fb_rpx:0,fb_rpz:2,fb_dt:Math.fround(1/15)})
 for(const p of w.players)w.vars.set(p,{fb_kx:1,fb_ky:0,fb_kz:0,fb_ks:1,fb_kstep:1,fb_seq:0,fb_key:0,fb_f_seq:0,fb_force_req:0,fb_t_pow:1,fb_t_ang:0,fb_t_up:0})
 w.run=(g,e)=>executeGraph(g,w,e)
 w.roster=()=>w.run(listen,{api:'When Timer Is Triggered',timer:'fb_roster'})
 w.key=(seat,key,g=force)=>w.run(g,{signal:'fb_input',params:[key,seat]})
 w.snapshot=(seat,x,y,z,s,request)=>w.run(force,{signal:'fb_force',params:[seat,x,y,z,s,request]})
 return w
}
const results=[]
const near=(a,b)=>assert(Math.abs(a-b)<.0001,`${a} != ${b}`)
{
 const w=world();w.run(listen,{api:'When Entity Is Created',entity:C})
 assert.equal(w.timers.length,1);assert.equal(w.timers[0].name,'fb_roster')
 assert.equal(w.vars.get(C).fb_player1_e,11);assert.equal(w.vars.get(C).fb_player2_e,55)
 assert.equal(w.vars.get(C).fb_follow_char,155,'PC in second seat must be followed')
 w.run(listen,{signal:'kit_state',params:['G',1,[0,0,0],[0,0,0],[0,0,0],0]})
 assert.deepEqual(w.prints,['fb-goal'],'goal marker is handled once by the listener')
 const seats=w.replies.filter(r=>r.name==='fb_input');assert.deepEqual(seats.map(r=>[r.target,...r.params]),[[11,-100,1],[55,-100,2]])
 w.players.reverse();w.roster();assert.equal(w.vars.get(C).fb_player1_e,11,'enumeration order cannot swap seats')
 w.key(2,4,listen);assert.equal(w.vars.get(55).fb_seq,1);assert.equal(w.vars.get(11).fb_seq,0)
 w.key(2,25,panel);assert.equal(w.vars.get(55).fb_t_ang,5);assert.equal(w.vars.get(11).fb_t_ang,0)
 for(const seat of [0,-1,3,5])for(const g of [listen,panel,force]){const before=JSON.stringify([...w.vars]);w.key(seat,1,g);assert.equal(JSON.stringify([...w.vars]),before,'invalid seat writes nothing')}
 w.players=[11];w.positions.delete(155);w.roster();assert.equal(w.vars.get(C).fb_player2_e,0);assert.equal(w.vars.get(C).fb_char2_e,0);assert.equal(w.vars.get(C).fb_follow_char,111)
 w.players=[55,11];w.positions.set(155,[4,0,0]);w.roster();assert.equal(w.vars.get(C).fb_player2_e,55)
 w.characters.set(55,[255]);w.positions.set(255,[9,0,0]);w.roster();assert.equal(w.vars.get(C).fb_char2_e,255,'refresh ownership even while old character remains in scene')
 results.push({stableRoster:true,noPlayerIdAssumption:true,runtimeEntities:[11,55],lateJoin:true,rejoin:true,characterReplacement:true,pcSecond:true})
}
for(const seat of [1,2]){
 const w=world();w.roster();const p=seat===1?11:55,other=seat===1?55:11
 // Walk the actual +/-/step/preset graph before a complete snapshot overrides drift.
 for(const k of [34,39,34,36,38,39,32,37,45,39,33,9,43])w.key(seat,k)
 near(w.vars.get(p).fb_ky,1.2);near(w.vars.get(p).fb_ks,1)
 const otherBefore=JSON.stringify(w.vars.get(other)), dt=w.vars.get(B).fb_dt
 w.snapshot(seat,.5,1.2,.7,1.4,1)
 const v=w.vars.get(p);near(v.fb_fx*3*dt,-9.8);near(v.fb_fy*3*dt,8.4);near(v.fb_fz*3*dt,7)
 assert.equal(v.fb_f_seq,1);assert.equal(w.replies.at(-1).target,p);assert.deepEqual(w.replies.at(-1).params,[-101,1])
 w.snapshot(seat,.5,1.2,.7,1.4,1);assert.equal(v.fb_f_seq,1,'retry cannot create a second pulse')
 w.snapshot(seat,99,-99,99,9,0);assert.equal(v.fb_f_seq,1,'stale snapshot cannot overwrite accepted values');near(v.fb_ky,1.2)
 w.characters.set(p,[]);w.snapshot(seat,1,.25,0,1,2);assert.equal(v.fb_f_seq,1);assert.deepEqual(w.replies.at(-1).params,[-102,2])
 w.characters.set(p,[p===11?111:155]);w.snapshot(seat,1,.25,0,1,3);assert.equal(v.fb_f_seq,2)
 assert.equal(JSON.stringify(w.vars.get(other)),otherBefore)
 results.push({seat,fullInputSequence:true,typedTuple:true,verticalDeltaV:8.4,retryDedup:true,staleRejected:true,missingCharacterReply:true})
}
console.log(JSON.stringify({status:'PASS',graphs:{listen:listen.node_count,force:force.node_count,panel:panel.node_count},results},null,2))
