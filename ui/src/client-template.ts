/**
 * ui/src/client-template.ts — 客户端控件实例 → 客户端控件模板（M4.5 C-TEMPLATE，队友 C）
 *
 * wire 依据（证据 evidence/2026-10-16-clientui-templates/raw/，不再重新差分）：
 *   模板记录 = 实例记录副本「f501=新ID + 去 f504 + 在 f502{11 家族5} 之后追加
 *              f502{12{seq}}（家族6）+ f502{14{}}（家族4，空实例表）」；
 *   模板记录无 f504、进 root9 顶层索引；模板 GUID = InstantiateClientUIControl 的模板索引；
 *   seq = 图内模板序号 max+1（container-subtree.maxTemplateSeqOf）。
 *   样本：import-probe-bundle-v4.gil 模板 1073741869/1871/1872/1873；
 *         template-to-layout-v5.gil 实例 1073741874/1876。
 *
 * 约束：
 *   - 源必须是官方客户端控件实例（kind 以 client- 开头、fam 含 5、有 f504）；
 *   - 拒绝 client-container（容器模板走既有 assets:ui container save-template）；
 *   - 拒绝已是模板（fam 含 4）与已带模板家族槽（fam 含 3/6）的源——后两者无差分样本，fail-closed；
 *   - ID 分配沿用 create.ts 的避让扫描（>= 1073742500 安全段，禁止 max+1 直推）；
 *   - 只读返回候选整文件字节；写回由 CLI 负责。
 */

import { buildFile, encodeVarint, readUint32BE } from '../../src/injector/binary.js'
import {
  emitWireMessage,
  parseWireMessage,
  type WireField
} from '../../src/cli/static_assembly/wire.js'
import { remapUiRecordVarints, setUiControlName } from '../../src/cli/gil_ui.js'
import { allocateClientContainerId } from './create.js'
import { maxTemplateSeqOf } from './container-subtree.js'
import { firstVarint, packedVarints, parseRoot9, recordNameOf } from './record.js'

const SELF_FIELD = 501
const FAMILY_FIELD = 502
const PARENT_FIELD = 504
const FAMILY_OFFICIAL = 5
const FAMILY_SEQ = 6
const FAMILY_TEMPLATE = 4
const FAMILY_INSTANCE = 3

function encodePackedVarints(values: readonly number[]): Uint8Array {
  return Uint8Array.from(values.flatMap((value) => Array.from(encodeVarint(value))))
}

/** f502 家族槽的类型标（槽内 f502 varint；非家族槽返回 undefined） */
function familyTypeOf(field: WireField): number | undefined {
  if (field.number !== FAMILY_FIELD || field.wire !== 2) return undefined
  const sub = parseWireMessage(field.value as Uint8Array)
  return sub ? firstVarint(sub, FAMILY_FIELD) : undefined
}

function familySlotIndex(fields: readonly WireField[], type: number): number {
  return fields.findIndex((field) => familyTypeOf(field) === type)
}

function familySlots(fields: readonly WireField[], type: number): WireField[] {
  return fields.filter((field) => familyTypeOf(field) === type)
}

function hasNestedField(field: WireField, number: number): boolean {
  if (field.number !== FAMILY_FIELD || field.wire !== 2) return false
  const sub = parseWireMessage(field.value as Uint8Array)
  return sub !== undefined && sub.some((item) => item.number === number && item.wire === 2)
}

/** f502{12{f501=seq}, f501=2, f502=6} —— v4 模板 1871 的模板序号槽 */
function makeSeqSlot(seq: number): WireField {
  return {
    number: FAMILY_FIELD,
    wire: 2,
    value: emitWireMessage([
      {
        number: 12,
        wire: 2,
        value: emitWireMessage([{ number: SELF_FIELD, wire: 0, value: seq }])
      },
      { number: SELF_FIELD, wire: 0, value: 2 },
      { number: FAMILY_FIELD, wire: 0, value: FAMILY_SEQ }
    ])
  }
}

/** f502{14{}, f501=4, f502=4} —— v4 模板 1871 的空实例表槽 */
function makeEmptyInstanceSlot(): WireField {
  return {
    number: FAMILY_FIELD,
    wire: 2,
    value: emitWireMessage([
      { number: 14, wire: 2, value: new Uint8Array(0) },
      { number: SELF_FIELD, wire: 0, value: FAMILY_TEMPLATE },
      { number: FAMILY_FIELD, wire: 0, value: FAMILY_TEMPLATE }
    ])
  }
}

function readSeqSlot(fields: readonly WireField[]): number | undefined {
  const slot = fields.find((field) => familyTypeOf(field) === FAMILY_SEQ)
  if (!slot) return undefined
  const sub = parseWireMessage(slot.value as Uint8Array)
  const wrapper = sub?.find((item) => item.number === 12 && item.wire === 2)
  const inner = wrapper ? parseWireMessage(wrapper.value as Uint8Array) : undefined
  return inner ? firstVarint(inner, SELF_FIELD) : undefined
}

function withRoot9Section(bytes: Uint8Array, mutate: (section: WireField[]) => void): Uint8Array {
  const top = parseWireMessage(bytes.subarray(20, bytes.length - 4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const root9 = top.find((field) => field.number === 9 && field.wire === 2)
  if (!root9) throw new Error('[error] root9 section missing')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] invalid root 9 section')
  mutate(section)
  root9.value = emitWireMessage(section)
  return buildFile(emitWireMessage(top), {
    schema: readUint32BE(bytes, 4),
    headTag: readUint32BE(bytes, 8),
    fileType: readUint32BE(bytes, 12),
    tailTag: readUint32BE(bytes, bytes.length - 4)
  })
}

function insertRecordBeforeTail(section: WireField[], record: Uint8Array): void {
  // root9 形态恒为 501(索引) | 502×N(记录) | 503(尾标)：新记录插在尾标之前
  const tailAt = section.findIndex((field) => field.number === 503 && field.wire === 0)
  const at = tailAt >= 0 ? tailAt : section.length
  section.splice(at, 0, { number: FAMILY_FIELD, wire: 2, value: record })
}

function appendIndexEntry(section: WireField[], id: number): void {
  const indexField = section.find((field) => field.number === SELF_FIELD && field.wire === 2)
  if (!indexField) throw new Error('[error] root9 顶层索引（f501）缺失')
  const ids = packedVarints(indexField.value as Uint8Array)
  if (!ids.includes(id)) {
    ids.push(id)
    indexField.value = encodePackedVarints(ids)
  }
}

function uniqueName(taken: ReadonlySet<string>, base: string): string {
  if (!taken.has(base)) return base
  for (let suffix = 1; ; suffix += 1) {
    const candidate = `${base}_${suffix}`
    if (!taken.has(candidate)) return candidate
  }
}

export interface CreateClientControlTemplateOptions {
  /** 源客户端控件实例 ID（有 f504、fam 含 5、kind 以 client- 开头） */
  sourceId: number
  /** 钉模板 ID（缺省走避让扫描；显式值须 >= 1073742500 且空闲） */
  templateId?: number
  /** 模板名（缺省 <源名>_tpl；重名自动 _1/_2） */
  name?: string
}

export interface CreateClientControlTemplateResult {
  bytes: Uint8Array
  templateId: number
  seq: number
  sourceId: number
  sourceKind: string
  sourceName: string
  name: string
  /** 本次新增的记录 ID（当前恒为 [templateId]；保留给多记录模板扩展） */
  recordIds: number[]
  /** 分配前的图内最大模板序号（seq = previousMaxSeq + 1） */
  previousMaxSeq: number
}

/**
 * 客户端控件实例 → 客户端控件模板（只读候选）。
 * 不移动源记录、不改父记录 children、不改布局；只新增一条顶层模板记录并追加索引。
 */
export function createClientControlTemplate(
  bytes: Uint8Array,
  options: CreateClientControlTemplateOptions
): CreateClientControlTemplateResult {
  const parsed = parseRoot9(bytes)
  const source = parsed.recordsById.get(options.sourceId)
  if (!source) throw new Error(`[error] 客户端控件不存在: ${options.sourceId}`)

  // 源形态门（fail-closed：只做已确证 wire，拒绝样本外形态）
  if (!source.kind.startsWith('client-')) {
    throw new Error(
      `[error] 源记录 ${options.sourceId} 不是客户端控件（kind=${source.kind}；须 client-*）`
    )
  }
  if (source.kind === 'client-container') {
    throw new Error(
      `[error] 源记录 ${options.sourceId} 是客户端控件容器（client-container）——容器模板走既有 assets:ui container save-template`
    )
  }
  if (source.familyTypes.includes(FAMILY_TEMPLATE)) {
    throw new Error(`[error] 源记录 ${options.sourceId} 已是模板（fam 含 4），不能再次存为模板`)
  }
  if (source.familyTypes.includes(FAMILY_INSTANCE) || source.familyTypes.includes(FAMILY_SEQ)) {
    throw new Error(
      `[error] 源记录 ${options.sourceId} 已带模板家族槽（fam [${source.familyTypes.join(',')}]）——` +
        '本轮只支持官方 client 控件实例（fam 5）；模板实例再存为模板无差分样本'
    )
  }
  if (!source.familyTypes.includes(FAMILY_OFFICIAL)) {
    throw new Error(
      `[error] 源记录 ${options.sourceId} 缺家族 5 描述符（fam [${source.familyTypes.join(',')}]）`
    )
  }
  if (source.parentId === null) {
    throw new Error(`[error] 源记录 ${options.sourceId} 没有 f504 父引用（须为布局/容器下的实例）`)
  }

  const previousMaxSeq = maxTemplateSeqOf(bytes)
  const seq = previousMaxSeq + 1
  const templateId = allocateClientContainerId(parsed, options.templateId)

  const taken = new Set(parsed.records.map((record) => record.name))
  const baseName = options.name ?? `${source.name || 'client_control'}_tpl`
  const name = uniqueName(taken, baseName)

  // 克隆记录：全记录自引用 → 新模板 ID；删 f504；在 f502{11} 之后插入序号/空实例表槽
  let record = remapUiRecordVarints(source.raw, { [source.id]: templateId })
  const rawFields = parseWireMessage(record)
  if (!rawFields) throw new Error(`[error] 源记录解析失败: ${options.sourceId}`)

  const selfField = rawFields.find((field) => field.number === SELF_FIELD && field.wire === 0)
  if (!selfField) throw new Error(`[error] 源记录缺 f501: ${options.sourceId}`)
  selfField.value = templateId

  const fields = rawFields.filter((field) => !(field.number === PARENT_FIELD && field.wire === 0))
  const officialIndex = fields.findIndex(
    (field) => familyTypeOf(field) === FAMILY_OFFICIAL && hasNestedField(field, 11)
  )
  if (officialIndex < 0) {
    throw new Error(`[error] 源记录 ${options.sourceId} 缺少 f502{11} 家族 5 槽（client 控件形态不符）`)
  }
  fields.splice(officialIndex + 1, 0, makeSeqSlot(seq), makeEmptyInstanceSlot())
  record = setUiControlName(emitWireMessage(fields), name)

  const out = withRoot9Section(bytes, (section) => {
    insertRecordBeforeTail(section, record)
    appendIndexEntry(section, templateId)
  })

  // ---- 自检（失败即抛错，不返回半成品） ----
  const after = parseRoot9(out)
  const created = after.recordsById.get(templateId)
  if (!created) throw new Error(`[error] 自检失败：新模板记录回读不到: ${templateId}`)
  if (created.kind !== source.kind) {
    throw new Error(`[error] 自检失败：kind ${created.kind} ≠ 源 ${source.kind}`)
  }
  if (!created.familyTypes.includes(FAMILY_TEMPLATE)) {
    throw new Error(`[error] 自检失败：新模板缺家族 4（fam [${created.familyTypes.join(',')}]）`)
  }
  if (!created.familyTypes.includes(FAMILY_SEQ) || !created.familyTypes.includes(FAMILY_OFFICIAL)) {
    throw new Error(`[error] 自检失败：新模板家族不完整（fam [${created.familyTypes.join(',')}]）`)
  }
  if (created.parentId !== null) {
    throw new Error(`[error] 自检失败：新模板仍有 f504 父引用 ${created.parentId}`)
  }
  if (!after.indexIds.has(templateId)) {
    throw new Error(`[error] 自检失败：新模板 ${templateId} 未进入 root9 顶层索引`)
  }
  if (created.name !== name) {
    throw new Error(`[error] 自检失败：模板名 ${created.name} ≠ 期望 ${name}`)
  }

  // 12/14 槽必须各一个、位置紧邻、载荷正确
  const seqSlots = familySlots(created.fields, FAMILY_SEQ)
  const templateSlots = familySlots(created.fields, FAMILY_TEMPLATE)
  if (seqSlots.length !== 1 || templateSlots.length !== 1) {
    throw new Error(
      `[error] 自检失败：12/14 槽数量异常（seq=${seqSlots.length} template=${templateSlots.length}）`
    )
  }
  const seqIndex = created.fields.indexOf(seqSlots[0]!)
  const templateIndex = created.fields.indexOf(templateSlots[0]!)
  const officialSlotIndex = created.fields.findIndex(
    (field) => familyTypeOf(field) === FAMILY_OFFICIAL && hasNestedField(field, 11)
  )
  if (!(officialSlotIndex >= 0 && seqIndex === officialSlotIndex + 1 && templateIndex === seqIndex + 1)) {
    throw new Error('[error] 自检失败：12/14 槽未紧跟在 f502{11} 之后')
  }
  if (readSeqSlot(created.fields) !== seq) {
    throw new Error(`[error] 自检失败：模板序号 ${readSeqSlot(created.fields)} ≠ ${seq}`)
  }
  if (maxTemplateSeqOf(out) !== seq) {
    throw new Error(`[error] 自检失败：图内最大模板序号 ${maxTemplateSeqOf(out)} ≠ ${seq}`)
  }
  const templateSub = parseWireMessage(templateSlots[0]!.value as Uint8Array)
  const instanceList = templateSub?.find((field) => field.number === 14 && field.wire === 2)
  if (!instanceList || (instanceList.value as Uint8Array).length !== 0) {
    throw new Error('[error] 自检失败：f502{14} 不是空实例表')
  }
  if (firstVarint(templateSub, SELF_FIELD) !== FAMILY_TEMPLATE || firstVarint(templateSub, FAMILY_FIELD) !== FAMILY_TEMPLATE) {
    throw new Error('[error] 自检失败：f502{14} 家族标不是 4/4')
  }

  // 源记录与父记录必须逐字节不变（模板只是新增，不移动/改写源）
  const sourceAfter = after.recordsById.get(source.id)
  if (!sourceAfter || Buffer.compare(Buffer.from(sourceAfter.raw), Buffer.from(source.raw)) !== 0) {
    throw new Error(`[error] 自检失败：源记录 ${source.id} 字节被改动`)
  }
  if (source.parentId !== null) {
    const parentAfter = after.recordsById.get(source.parentId)
    const parentBefore = parsed.recordsById.get(source.parentId)
    if (
      !parentAfter ||
      !parentBefore ||
      Buffer.compare(Buffer.from(parentAfter.raw), Buffer.from(parentBefore.raw)) !== 0
    ) {
      throw new Error(`[error] 自检失败：父记录 ${source.parentId} 字节被改动`)
    }
  }

  // 名字回读用 recordNameOf 再核一次（setUiControlName 未命中时上面的 name 断言会失败）
  if (recordNameOf(created.fields, created.raw) !== name) {
    throw new Error('[error] 自检失败：模板名组件未写入')
  }

  return {
    bytes: out,
    templateId,
    seq,
    sourceId: source.id,
    sourceKind: source.kind,
    sourceName: source.name,
    name,
    recordIds: [templateId],
    previousMaxSeq
  }
}
