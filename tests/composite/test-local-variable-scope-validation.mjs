// @status: active (2026-11-30; root/Composite node IDs have independent scopes)
// Run after npm run build: node tests/composite/test-local-variable-scope-validation.mjs
import assert from 'node:assert/strict'
import {validateLocalVariableTypeConsistency as validate} from '../../dist/src/compiler/ir_to_gia_transform/index.js'

const get = type => ({id:4,type:'get_local_variable',args:[{type,value:null}]})
const set = type => ({id:6,type:'set_local_variable',args:[
  {type:'conn',value:{node_id:4,index:0,type:'localVariable'}},{type,value:0}
]})
const ir = (root,impls=[]) => ({nodes:root,compositeDefs:impls.map((implNodes,i)=>({name:'scope-'+i,implNodes}))})

// Football render: root n4 is entity, fb_drive_ball n4 is float. This valid
// document previously failed with the type of an unrelated root node.
assert.doesNotThrow(()=>validate(ir([get('entity')],[[get('float'),set('float')]])))
// The inverse used to escape validation: root entity falsely legitimized an
// entity assignment into a Composite float local.
assert.throws(()=>validate(ir([get('entity')],[[get('float'),set('entity')]])),/scope-0.*entity.*float/)
// A Composite local must also be checked when the root has no matching node ID.
assert.throws(()=>validate(ir([],[[get('float'),set('entity')]])),/scope-0.*entity.*float/)
assert.doesNotThrow(()=>validate(ir([],[[get('entity'),set('entity')],[get('float'),set('float')]])))
assert.throws(()=>validate(ir([get('int_list'),set('vec3')])),/vec3.*int_list/)
assert.doesNotThrow(()=>validate(ir([{id:1,type:'set_local_variable',args:[{type:'str',value:'client-local'},{type:'float',value:0}]}])))
console.log('PASS: 6 root/Composite local-variable scope cases')
