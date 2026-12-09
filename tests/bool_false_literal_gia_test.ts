// @ts-nocheck
/**
 * bool 字面量 false 编码回归（2026-12-09，O-2026-12-09-1）。
 *
 * 缺陷：IR `{type:'bool', value:false}` 经 IR→GIA 后运行时为 true（enum 1）。
 * 真机铁证：足球 kit-listen `const held = f.localVariable('bool'); held.set(false)`
 * → 日志帧 [88] Get Local 953 / [89] Set Local 953 = Boolean=1，随后 NOT(1)=false 分支走反。
 * 根因：normalizeNodePinValuesEditorWire 把 bEnum.val=0 当"默认值零"清掉 alreadySetVal +
 * 清空 payload，引擎视为"未设置"→回退 bool 默认 true。2026-09-01 只保护了
 * set_node_graph_variable(323)/set_custom_variable(22)，漏了局部变量族 18/19。
 * 修复：set_local_variable(19) InParam[1] 与 get_local_variable(18) InParam[0] 的显式
 * bool false 保留 alreadySetVal=1 + bEnum{val:0}（同 set 族已验证形态）。
 *
 * Run: npx tsx tests/bool_false_literal_gia_test.ts
 */
import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

import { writeGiaFromIrJsonFile } from '../src/compiler/ir_to_gia_pipeline.js'
import { loadGiaProto } from '../src/injector/proto.js'

const ir = [
  {
    ir_version: 1,
    ir_type: 'node_graph',
    graph: {
      type: 'server',
      mode: 'beyond',
      sub_type: 'entity',
      id: 1073741825,
      name: '_GSTS_bool_false_literal_wire'
    },
    variables: [{ name: 'flag', type: 'bool', value: false }],
    nodes: [
      { id: 1, type: 'when_custom_variable_changes', next: [3] },
      // bool 局部变量：创建默认值 false（= 字面量 false）
      { id: 2, type: 'get_local_variable', args: [{ type: 'bool', value: false }] },
      {
        id: 3,
        type: 'set_local_variable',
        args: [
          { type: 'conn', value: { node_id: 2, index: 0, type: 'local_variable' } },
          { type: 'bool', value: false }
        ],
        next: [4]
      },
      {
        id: 4,
        type: 'set_local_variable',
        args: [
          { type: 'conn', value: { node_id: 2, index: 0, type: 'local_variable' } },
          { type: 'bool', value: true }
        ],
        next: [5]
      },
      // 非 bool 对照：int 0 仍是编辑器零值形态（不能把其它类型改坏）
      {
        id: 5,
        type: 'set_local_variable',
        args: [
          { type: 'conn', value: { node_id: 6, index: 0, type: 'local_variable' } },
          { type: 'int', value: 0 }
        ],
        next: [7]
      },
      { id: 6, type: 'get_local_variable', args: [{ type: 'int', value: 0 }] },
      // bool 节点参数 false（图变量写值，2026-09-01 已修家族的回归护栏）
      {
        id: 7,
        type: 'set_node_graph_variable',
        args: [
          { type: 'str', value: 'flag' },
          { type: 'bool', value: false }
        ],
        next: []
      }
    ],
    edges: null
  }
]

const tmp = mkdtempSync(join(tmpdir(), 'gsts-bool-false-literal-'))
const irPath = join(tmp, 'case.json')
const giaPath = join(tmp, 'case.gia')
writeFileSync(irPath, JSON.stringify(ir))
writeGiaFromIrJsonFile(irPath, giaPath, {}, () => {})

const { rootMessage } = loadGiaProto()
const bytes = new Uint8Array(readFileSync(giaPath))
const root = rootMessage.decode(bytes.slice(20, -4))
const nodes = root.graph?.graph?.inner?.graph?.nodes ?? []

const byGid = (gid: number) => nodes.filter((n: any) => Number(n.genericId?.nodeId) === gid)
const pinOf = (node: any, kind: number, index: number) =>
  (node.pins ?? []).find(
    (p: any) => Number(p.i1?.kind) === kind && Number(p.i1?.index) === index
  )
const innerOf = (pin: any) => pin?.value?.bConcreteValue?.value
const pinHex = (pin: any) => Buffer.from(pin.value.$type.encode(pin.value).finish()).toString('hex')

const gets = byGid(18)
const sets = byGid(19)
assert.equal(gets.length, 2, 'two get_local_variable nodes (bool + int)')
assert.equal(sets.length, 3, 'three set_local_variable nodes (bool false / true / int 0)')

// 1) bool 局部变量 Set false → 显式 0 + alreadySetVal（修复前：空 payload、无 asv → 引擎回退 true）
const boolGet = gets.find((n: any) => innerOf(pinOf(n, 3, 0))?.itemType?.type_server?.type === 4)
assert.ok(boolGet, 'bool get_local_variable exists')
const getFalse = pinOf(boolGet, 3, 0)
assert.equal(innerOf(getFalse)?.bEnum?.val, 0, 'bool get default must encode false as 0')
assert.equal(innerOf(getFalse)?.alreadySetVal, true, 'bool get default must keep alreadySetVal')
assert.match(pinHex(getFalse), /d206020800$/, 'bool get default bytes end with bEnum{val:0}')

const boolSets = sets.filter((n: any) => innerOf(pinOf(n, 3, 1))?.itemType?.type_server?.type === 4)
assert.equal(boolSets.length, 2, 'two bool set_local_variable nodes')
const setFalse = boolSets.find((n: any) => innerOf(pinOf(n, 3, 1))?.bEnum?.val === 0)
const setTrue = boolSets.find((n: any) => innerOf(pinOf(n, 3, 1))?.bEnum?.val === 1)
assert.ok(setFalse, 'set_local_variable(false) must encode 0')
assert.ok(setTrue, 'set_local_variable(true) must encode 1')
assert.equal(innerOf(pinOf(setFalse, 3, 1))?.alreadySetVal, true, 'set false keeps alreadySetVal')
assert.match(pinHex(pinOf(setFalse, 3, 1)), /d206020800$/, 'set false bytes end with bEnum{val:0}')
assert.match(pinHex(pinOf(setTrue, 3, 1)), /d206020801$/, 'set true bytes end with bEnum{val:1}')

// 2) bool 节点参数 false（已修家族）保持 0
const graphVarSet = byGid(323)[0]
assert.ok(graphVarSet, 'set_node_graph_variable exists')
const graphVarFalse = pinOf(graphVarSet, 3, 1)
assert.equal(innerOf(graphVarFalse)?.bEnum?.val, 0, 'bool node param must encode false as 0')
assert.equal(innerOf(graphVarFalse)?.alreadySetVal, true, 'bool node param keeps alreadySetVal')

// 3) 非 bool 对照：int 0 仍是零值形态（无 alreadySetVal、空 bInt），其它类型不动
const intSet = sets.find(
  (n: any) => innerOf(pinOf(n, 3, 1))?.itemType?.type_server?.type === 3
)
assert.ok(intSet, 'int set_local_variable exists')
const intInner = innerOf(pinOf(intSet, 3, 1))
assert.deepEqual({ ...intInner.bInt }, {}, 'int 0 must stay editor zero form (empty bInt)')
assert.ok(!intInner.alreadySetVal, 'int 0 must not gain alreadySetVal')

console.log('PASS bool false literal GIA wire: false=0 / true=1 (server 18/19/323)')
