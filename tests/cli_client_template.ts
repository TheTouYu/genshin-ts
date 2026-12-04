// 客户端控件模板创建单测（M4.5 C-TEMPLATE，队友 C）。
// 起点：evidence/2026-10-16-clientui-templates/raw/template-to-layout-v5.gil（v4 模板 + v5 布局实例）
// 链路：宿主 create 能力建容器 → 建 client-textbox 实例 → createClientControlTemplate
//       → 回读断言模板 wire（去 f504 / fam 5,6,4 / 12{seq} / 14{} / root9 索引 / 源与父不变）
//       → 幂等（同输入同字节）+ 错误路径（模板源/容器源/非 client/无 f504/ID 冲突）
// 运行：npx tsx tests/cli_client_template.ts   （纯内存，不写盘）
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

import {
  collectUsedControlIds,
  createClientContainerCandidate,
  createClientControlCandidate
} from '../ui/src/create.js'
import { createClientControlTemplate } from '../ui/src/client-template.js'
import { maxTemplateSeqOf } from '../ui/src/container-subtree.js'
import { firstVarint, packedVarints, parseRoot9 } from '../ui/src/record.js'
import { parseWireMessage, type WireField } from '../src/cli/static_assembly/wire.js'

const REPO = path.resolve(import.meta.dirname, '..')
const FIXTURE = path.join(
  REPO,
  'evidence',
  '2026-10-16-clientui-templates',
  'raw',
  'template-to-layout-v5.gil'
)
const LAYOUT_ID = 1073741825
const TEMPLATE_SAMPLE_ID = 1073741869
const INSTANCE_SAMPLE_ID = 1073741874
const SAFE_ID_FLOOR = 1073742500

let passed = 0
let failed = 0
function check(name: string, ok: boolean, detail?: string): void {
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ` | ${detail}` : ''}`)
  if (ok) passed++
  else failed++
}
function sha256(bytes: Uint8Array): string {
  return createHash('sha256').update(Buffer.from(bytes)).digest('hex')
}
function throwsWith(fn: () => unknown, pattern: RegExp): { ok: boolean; message: string } {
  try {
    fn()
    return { ok: false, message: '(no throw)' }
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error)
    return { ok: pattern.test(message), message }
  }
}
function familyTypeOf(field: WireField): number | undefined {
  if (field.number !== 502 || field.wire !== 2) return undefined
  const sub = parseWireMessage(field.value as Uint8Array)
  return sub ? firstVarint(sub, 502) : undefined
}
function familySlots(fields: readonly WireField[], type: number): WireField[] {
  return fields.filter((field) => familyTypeOf(field) === type)
}
function seqOf(fields: readonly WireField[]): number | undefined {
  const slot = familySlots(fields, 6)[0]
  if (!slot) return undefined
  const sub = parseWireMessage(slot.value as Uint8Array)
  const wrapper = sub?.find((field) => field.number === 12 && field.wire === 2)
  const inner = wrapper ? parseWireMessage(wrapper.value as Uint8Array) : undefined
  return inner ? firstVarint(inner, 501) : undefined
}

// ---- 0. 证据图基线 ----
const baseBytes = new Uint8Array(fs.readFileSync(FIXTURE))
const base = parseRoot9(baseBytes)
check('fixture v5 has template sample 1869', base.recordsById.get(TEMPLATE_SAMPLE_ID)?.familyTypes.includes(4) === true)
check('fixture v5 has instance sample 1874', base.recordsById.get(INSTANCE_SAMPLE_ID)?.familyTypes.includes(3) === true)

// ---- 1. 宿主 create：容器（模板+布局实例四件套）→ client-textbox 实例 ----
const container = createClientContainerCandidate(baseBytes, {
  surface: { kind: 'layout', layoutId: LAYOUT_ID },
  name: 'QAX测试容器'
})
const afterContainer = parseRoot9(container.bytes)
check('container layout instance exists', afterContainer.recordsById.get(container.containerId)?.kind === 'client-container')
check('container layout child is container-node', afterContainer.recordsById.get(container.childId)?.kind === 'client-container-node')

const textbox = createClientControlCandidate(container.bytes, {
  kind: 'client-textbox',
  surface: { kind: 'container', containerId: container.childId },
  name: 't_textbox'
})
const afterTextbox = parseRoot9(textbox.bytes)
const textboxRecord = afterTextbox.recordsById.get(textbox.newId)
check('textbox instance exists', textboxRecord !== undefined)
check('textbox instance kind = client-textbox', textboxRecord?.kind === 'client-textbox')
check('textbox instance fam = [5]', textboxRecord?.familyTypes.length === 1 && textboxRecord.familyTypes[0] === 5)
check('textbox instance parent = container child', textboxRecord?.parentId === container.childId)
const parentMemberField = afterTextbox.recordsById.get(container.childId)?.fields.find(
  (field) => field.number === 503 && field.wire === 2
)
const parentMembers = parentMemberField ? packedVarints(parentMemberField.value as Uint8Array) : []
check('textbox parent records child id', parentMembers.includes(textbox.newId), parentMembers.join(','))

// ---- 2. 创建模板 ----
const preTemplateMaxSeq = maxTemplateSeqOf(textbox.bytes)
const created = createClientControlTemplate(textbox.bytes, { sourceId: textbox.newId })
const usedBefore = collectUsedControlIds(parseRoot9(textbox.bytes))
let expectedId = SAFE_ID_FLOOR
while (usedBefore.has(expectedId)) expectedId++
check('template id = 避让扫描首个空闲 >= 1073742500', created.templateId === expectedId, `got ${created.templateId}, expected ${expectedId}`)
check(
  'template seq = 图内 max+1',
  created.previousMaxSeq === preTemplateMaxSeq && created.seq === preTemplateMaxSeq + 1,
  `max ${preTemplateMaxSeq} -> ${created.seq}`
)
check('template sourceId/kind echoed', created.sourceId === textbox.newId && created.sourceKind === 'client-textbox')
check('template default name = <source>_tpl', created.name === 't_textbox_tpl', created.name)
check('recordIds = [templateId]', created.recordIds.length === 1 && created.recordIds[0] === created.templateId)

const out = parseRoot9(created.bytes)
const template = out.recordsById.get(created.templateId)
check('template record exists', template !== undefined)
check('template kind same as source', template?.kind === 'client-textbox', template?.kind)
check('template fam contains 4/5/6', template !== undefined && [4, 5, 6].every((type) => template.familyTypes.includes(type)), template?.familyTypes.join(','))
check('template has no f504', template !== undefined && !template.fields.some((field) => field.number === 504 && field.wire === 0) && template.parentId === null)
check('template in root9 top index', out.indexIds.has(created.templateId))
check('template name read back', template?.name === 't_textbox_tpl', template?.name)
check('seq slot value', template !== undefined && seqOf(template.fields) === created.seq, String(template ? seqOf(template.fields) : 'n/a'))
check('one seq slot / one empty-instance slot', template !== undefined && familySlots(template.fields, 6).length === 1 && familySlots(template.fields, 4).length === 1)
const officialIndex = template?.fields.findIndex(
  (field) => familyTypeOf(field) === 5 && (() => {
    const sub = parseWireMessage(field.value as Uint8Array)
    return sub?.some((item) => item.number === 11 && item.wire === 2) === true
  })()
) ?? -1
const seqIndex = template ? template.fields.indexOf(familySlots(template.fields, 6)[0]!) : -1
const tplIndex = template ? template.fields.indexOf(familySlots(template.fields, 4)[0]!) : -1
check('12/14 slots directly after f502{11}', officialIndex >= 0 && seqIndex === officialIndex + 1 && tplIndex === seqIndex + 1)
const type4 = template ? familySlots(template.fields, 4)[0] : undefined
const type4Sub = type4 ? parseWireMessage(type4.value as Uint8Array) : undefined
const emptyInstanceTable = type4Sub?.find((field) => field.number === 14 && field.wire === 2)
check('f502{14} is empty instance table', emptyInstanceTable !== undefined && (emptyInstanceTable.value as Uint8Array).length === 0)
check('f502{14} family marks 4/4', firstVarint(type4Sub, 501) === 4 && firstVarint(type4Sub, 502) === 4)

// 源记录与父记录逐字节不变
const sourceAfter = out.recordsById.get(textbox.newId)
check('source record bytes unchanged', sourceAfter !== undefined && Buffer.compare(Buffer.from(sourceAfter.raw), Buffer.from(textboxRecord!.raw)) === 0)
const parentAfter = out.recordsById.get(container.childId)
check('parent record bytes unchanged', parentAfter !== undefined && Buffer.compare(Buffer.from(parentAfter.raw), Buffer.from(afterTextbox.recordsById.get(container.childId)!.raw)) === 0)
check('index has no dangling ids', [...out.indexIds].every((id) => out.recordsById.has(id)))
check('template did not move source parent pointer', sourceAfter?.parentId === container.childId)

// ---- 3. 幂等：同一输入重复调用 → 同字节/同 ID/同 seq/同名字 ----
const again = createClientControlTemplate(textbox.bytes, { sourceId: textbox.newId })
check('idempotent candidate sha', sha256(again.bytes) === sha256(created.bytes), sha256(created.bytes).slice(0, 16))
check('idempotent templateId/seq/name', again.templateId === created.templateId && again.seq === created.seq && again.name === created.name)

// ---- 4. 错误路径 ----
const templateSource = throwsWith(
  () => createClientControlTemplate(created.bytes, { sourceId: created.templateId }),
  /已是模板/
)
check('reject template source', templateSource.ok, templateSource.message)

const containerSource = throwsWith(
  () => createClientControlTemplate(container.bytes, { sourceId: container.containerId }),
  /client-container/
)
check('reject client-container source', containerSource.ok, containerSource.message)

const nonClient = throwsWith(
  () => createClientControlTemplate(textbox.bytes, { sourceId: LAYOUT_ID }),
  /不是客户端控件/
)
check('reject non-client source', nonClient.ok, nonClient.message)

const missing = throwsWith(
  () => createClientControlTemplate(textbox.bytes, { sourceId: 42 }),
  /不存在/
)
check('reject missing source', missing.ok, missing.message)

const parentless = throwsWith(
  () => createClientControlTemplate(textbox.bytes, { sourceId: 1073741877 }),
  /没有 f504/
)
check('reject parentless client node', parentless.ok, parentless.message)

const conflict = throwsWith(
  () => createClientControlTemplate(textbox.bytes, { sourceId: textbox.newId, templateId: textbox.newId }),
  /已被占用/
)
check('reject occupied explicit template id', conflict.ok, conflict.message)

const belowFloor = throwsWith(
  () => createClientControlTemplate(textbox.bytes, { sourceId: textbox.newId, templateId: 100 }),
  /1073742500/
)
check('reject explicit id below safe floor', belowFloor.ok, belowFloor.message)

// 名字去重：显式给源已有名字 → _1
const renamed = createClientControlTemplate(textbox.bytes, { sourceId: textbox.newId, name: 't_textbox' })
check('duplicate name gets _1 suffix', renamed.name === 't_textbox_1', renamed.name)

console.log(`PASS ${passed} / ${passed + failed} (failed ${failed})`)
if (failed > 0) process.exit(1)
