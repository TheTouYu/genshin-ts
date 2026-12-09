// @ts-nocheck
/**
 * 客户端图 bool false 字面量编码回归（2026-12-09，O-2026-12-09-1 客户端侧）。
 *
 * 缺陷：客户端图 IR 里 `set_local_variable('b', false)`（bool 值 pin = bEnum.val:0）
 * 经 clientIrToGia → normalizeClientNodesEditorWire 后被当成"默认零值"擦掉内层
 * alreadySetVal 并清空 payload，引擎视为"未设置"→ 回退 bool 默认 true。
 * 服务端侧同类擦除已在 commit 52535793 修复（路径 src/compiler/ir_to_gia_transform/index.ts
 * 的 isSetValuePin 覆盖 set_local_variable(19)/get_local_variable(18)）；客户端侧
 * 对应节点是 200081 Set / 200082 Get，漏在保护名单外。
 *
 * 客户端 wire 形态（真实编辑器样本 角色技能节点图\客户端信号_局部变量类型补充.gia
 * gid 200081 InParam[1] bool：内层 alreadySetVal=true + itemType type_client.type=5 +
 * bConcreteValue.indexOfConcrete=6；bool true 形态见 scripts/client-nodegraph/
 * smoke-local-variables.ts 的 'set bool literal' innerSet:true 断言）：
 *   显式 false = 内层 alreadySetVal=1 + bEnum{val:0}，与 true 形态同构、仅 val 不同。
 * 客户端 200082 Get 只有 InParam[0]=变量名（str），没有默认值锚，故本修复只覆盖 Set。
 *
 * Run: npx tsx tests/bool_false_literal_gia_client_test.ts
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
      type: 'client',
      mode: 'beyond',
      sub_type: 'creation_skill',
      id: 1082130433,
      name: '_GSTS_client_bool_false_literal_wire'
    },
    nodes: [
      { id: 1, type: 'node_graph_begins', next: [2] },
      // bool 局部变量 Set false（修复前：内层 alreadySetVal 被擦 → 引擎回退 true）
      {
        id: 2,
        type: 'set_local_variable',
        args: [
          { type: 'str', value: 'b' },
          { type: 'bool', value: false }
        ],
        next: [3]
      },
      // bool 局部变量 Set true：非默认值，修复前后都必须保留
      {
        id: 3,
        type: 'set_local_variable',
        args: [
          { type: 'str', value: 'b' },
          { type: 'bool', value: true }
        ],
        next: [4]
      },
      // 非 bool 对照：int 0 仍是编辑器零值形态（不得被 bool false 修复带偏）
      {
        id: 4,
        type: 'set_local_variable',
        args: [
          { type: 'str', value: 'n' },
          { type: 'int', value: 0 }
        ],
        next: [5]
      },
      // 客户端 200082 Get 只有变量名 InParam[0]，没有默认值锚（审计结论固化）
      { id: 5, type: 'get_local_variable', args: [{ type: 'str', value: 'b' }] }
    ]
  }
]

const tmp = mkdtempSync(join(tmpdir(), 'gsts-client-bool-false-literal-'))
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
    (p: any) => Number(p.i1?.kind) === kind && Number(p.i1?.index ?? 0) === index
  )
const innerOf = (pin: any) => pin?.value?.bConcreteValue?.value
const pinHex = (pin: any) => Buffer.from(pin.value.$type.encode(pin.value).finish()).toString('hex')

const sets = byGid(200081)
const gets = byGid(200082)
assert.equal(sets.length, 3, 'three set_local_variable nodes (bool false / true / int 0)')
assert.equal(gets.length, 1, 'one get_local_variable node')

const valuePins = sets.map((n: any) => pinOf(n, 3, 1))
const boolFalse = valuePins.find((p: any) => Number(p?.type) === 5 && Number(innerOf(p)?.bEnum?.val) === 0)
const boolTrue = valuePins.find((p: any) => Number(p?.type) === 5 && Number(innerOf(p)?.bEnum?.val) === 1)
const intZero = valuePins.find((p: any) => Number(p?.type) === 3)
assert.ok(boolFalse, 'set_local_variable(false) must encode bEnum.val=0')
assert.ok(boolTrue, 'set_local_variable(true) must encode bEnum.val=1')
assert.ok(intZero, 'set_local_variable(int 0) exists')

// 1) 核心回归：bool false 必须保留内层 alreadySetVal + 显式 bEnum 载荷
assert.equal(innerOf(boolFalse)?.alreadySetVal, true, 'bool false keeps inner alreadySetVal')
assert.match(pinHex(boolFalse), /d206020800$/, 'bool false bytes end with bEnum{val:0}')
// 类型元数据不变：pin type=5 / ioc=6 / itemType type_client.type=5
assert.equal(Number(boolFalse.type), 5, 'bool false pin type stays client bool(5)')
assert.equal(Number(boolFalse.value?.bConcreteValue?.indexOfConcrete), 6, 'bool ioc stays 6')
assert.equal(
  Number(innerOf(boolFalse)?.itemType?.type_client?.type),
  5,
  'bool itemType stays type_client.type=5'
)

// 2) bool true 不受影响（修复前已是 asv=true + bEnum.val=1）
assert.equal(innerOf(boolTrue)?.alreadySetVal, true, 'bool true keeps inner alreadySetVal')
assert.match(pinHex(boolTrue), /d206020801$/, 'bool true bytes end with bEnum{val:1}')

// 3) 非 bool 对照：int 0 仍是编辑器零值形态（无 alreadySetVal、空 bInt）
const intInner = innerOf(intZero)
assert.deepEqual({ ...intInner?.bInt }, {}, 'int 0 must stay editor zero form (empty bInt)')
assert.ok(!intInner?.alreadySetVal, 'int 0 must not gain alreadySetVal')

// 4) 变量名 pin 不受影响（普通 str 字面量，无 ConcreteBase 包裹）
const namePin = pinOf(sets[0], 3, 0)
assert.equal(String(namePin?.value?.bString?.val ?? ''), 'b', 'set name pin stays plain str')
assert.equal(Boolean(namePin?.value?.alreadySetVal), true, 'set name pin keeps outer alreadySetVal')

// 5) 客户端 Get 没有默认值锚：只有 InParam[0]=变量名 + OutParam[0]，不得出现 InParam[1]
const getNode = gets[0]
assert.ok(pinOf(getNode, 3, 0), 'get InParam[0] (variable name) exists')
assert.equal(pinOf(getNode, 3, 1), undefined, 'client get has no default-value anchor pin')

console.log(
  'PASS client bool false literal GIA wire: false=asv1+bEnum{0} / true=bEnum{1} / int0 unchanged (gid 200081)'
)
