// 回归：assembly_list 的 struct 具体化不能影响普通（int 等）列表。
// 2026-12-10：expandListLiterals 会把 int_list 字面量展开成 assembly_list(169)，旧逻辑强制要求 struct conn 会抛错。
import assert from 'node:assert/strict'
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { writeGiaFromIrJsonFile } from '../src/compiler/ir_to_gia_transform/shared.js'
import { decode_gia_file } from '../src/thirdparty/Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack/protobuf/decode.js'

const graphId = 1073741899
const ir = [{
  ir_version: 1, ir_type: 'node_graph',
  graph: { type: 'server', mode: 'beyond', sub_type: 'entity', id: graphId, name: '_int_list_regression' },
  variables: [],
  nodes: [
    { id: 1, type: 'when_entity_is_created', next: [2] },
    { id: 2, type: 'print_string', args: [{ type: 'str', value: 'ok' }] },
    // 普通 int 列表（无 struct 元素）：不能被 struct 特化误伤
    { id: 3, type: 'assembly_list', args: [{ type: 'int', value: 1 }, { type: 'int', value: 2 }] }
  ],
  compositeDefs: []
}]
const dir = mkdtempSync(path.join(os.tmpdir(), 'int-list-regression-'))
const irPath = path.join(dir, 'game.json')
writeFileSync(irPath, JSON.stringify(ir))
try {
  const out = writeGiaFromIrJsonFile(irPath)
  assert.equal(out.length, 1)
  const decoded = decode_gia_file(out[0].giaPath)
  const nodes = decoded.graph!.graph!.inner!.graph!.nodes || []
  const assembly = nodes.find((n) => Number(n.genericId?.nodeId) === 169)
  assert.ok(assembly, 'assembly_list(int) 节点应被编码')
  const pins = assembly.pins || []
  assert.ok(pins.every((p) => Number(p.type) !== 25 && Number(p.type) !== 26), '普通列表中不应出现 struct/struct_list 类型 pin')
  assert.equal((assembly.usingStruct || []).length, 0, '普通列表不应带 usingStruct 具体化')
  console.log('[ok] assembly_list(int) 正常编码，且没有 struct 具体化 pin')
} finally {
  rmSync(dir, { recursive: true, force: true })
}
