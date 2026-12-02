import { buildFile, encodeVarint, readUint32BE, readVarint } from '../injector/binary.js'
import { cssColorToArgb } from './static_assembly/library_css.js'
import {
  emitWireMessage,
  parseWireMessage,
  type WireField
} from './static_assembly/wire.js'

export type UiControlInfo = {
  id: number
  name: string
  layoutId: number
  /** 控件分类：template / textbox / interactive-button / custom-button / floating-page / close-button / container / control 等 */
  category: string
}

export type UiTransform = {
  position?: readonly [number, number]
  size?: readonly [number, number]
}

export type UiUpdateOptions = UiTransform & {
  name?: string
  content?: string
  textStyle?: UiTextStyleOptions
}

export type UiCloneOptions = UiUpdateOptions & {
  id: number
  /** 父容器记录 id（客户端控件挂到容器节点时用；缺省=默认布局） */
  parentId?: number
}

const TEXT = new TextEncoder()
const TEXT_DECODER = new TextDecoder()

function parseMessageFields(data: Uint8Array): WireField[] | undefined {
  return parseWireMessage(data)
}

function firstVarint(fields: readonly WireField[] | undefined, number: number): number | undefined {
  const field = fields?.find((item) => item.number === number && item.wire === 0)
  return typeof field?.value === 'number' ? field.value : undefined
}

function textOf(value: Uint8Array): string {
  try {
    return TEXT_DECODER.decode(value)
  } catch {
    return ''
  }
}

function utf8(value: string): Uint8Array {
  return TEXT.encode(value)
}

function parsePackedVarints(data: Uint8Array): number[] {
  const result: number[] = []
  let offset = 0
  while (offset < data.length) {
    const item = readVarint(data, offset)
    if (!item) break
    result.push(item.value >>> 0)
    offset = item.next
  }
  return result
}

function encodePackedVarints(values: readonly number[]): Uint8Array {
  return Uint8Array.from(values.flatMap((value) => Array.from(encodeVarint(value))))
}

function recordIdOf(record: Uint8Array): number | undefined {
  return firstVarint(parseMessageFields(record), 501)
}

function root9Records(top: readonly WireField[]): WireField[] {
  const root9 = top.find((field) => field.number === 9 && field.wire === 2)
  if (!root9) return []
  const section = parseMessageFields(root9.value as Uint8Array)
  return (section ?? []).filter((field) => field.number === 502 && field.wire === 2)
}

function findRecord(top: readonly WireField[], id: number): WireField | undefined {
  return root9Records(top).find((field) => recordIdOf(field.value as Uint8Array) === id)
}

function setUiControlId(record: Uint8Array, newId: number): Uint8Array {
  const fields = parseMessageFields(record)
  if (!fields) throw new Error('[error] invalid UI control record')
  return emitWireMessage(
    fields.map((field) =>
      field.number === 501 && field.wire === 0 ? { ...field, value: newId } : field
    )
  )
}

function setUiName(record: Uint8Array, name: string): Uint8Array {
  const fields = parseMessageFields(record)
  if (!fields) throw new Error('[error] invalid UI control record')
  return emitWireMessage(
    fields.map((field) => {
      if (field.number !== 505 || field.wire !== 2) return field
      const sub = parseMessageFields(field.value as Uint8Array)
      if (!sub) return field
      // 505[0] contains the control name string (field 12 -> 501)
      const nameField = sub.find((child) => child.number === 12 && child.wire === 2)
      if (!nameField) return field
      const nameMsg = parseMessageFields(nameField.value as Uint8Array)
      if (!nameMsg) return field
      const textField = nameMsg.find((child) => child.number === 501 && child.wire === 2)
      if (!textField) return field
      nameField.value = emitWireMessage(
        nameMsg.map((child) =>
          child === textField ? { ...child, value: utf8(name) } : child
        )
      )
      return { ...field, value: emitWireMessage(sub) }
    })
  )
}

function setUiContent(record: Uint8Array, content: string): Uint8Array {
  // 文本框内容路径：9.502.505[n].503.19.505.501
  // 按钮内容路径：9.502.505[n].503.43.502.502.505.501
  // 遍历所有 505 子记录，按上述两条路径替换第一个命中的文本。
  const fields = parseMessageFields(record)
  if (!fields) throw new Error('[error] invalid UI control record')
  let changed = false
  const out = fields.map((field) => {
    if (field.number !== 505 || field.wire !== 2 || changed) return field
    const sub = parseMessageFields(field.value as Uint8Array)
    if (!sub) return field
    const f503 = sub.find((child) => child.number === 503 && child.wire === 2)
    if (!f503) return field
    const f503msg = parseMessageFields(f503.value as Uint8Array)
    if (!f503msg) return field
    // 文本框路径
    const f19 = f503msg.find((child) => child.number === 19 && child.wire === 2)
    if (f19) {
      const f19msg = parseMessageFields(f19.value as Uint8Array)
      if (!f19msg) throw new Error('[error] invalid f19 container')
      const f505 = f19msg.find((child) => child.number === 505 && child.wire === 2)
      const f505msg = f505 ? parseMessageFields(f505.value as Uint8Array) : undefined
      const textField = f505msg?.find((child) => child.number === 501 && child.wire === 2)
      if (f505 && textField) {
        f505.value = emitWireMessage(
          f505msg!.map((child) => (child === textField ? { ...child, value: utf8(content) } : child))
        )
        f19.value = emitWireMessage(f19msg)
        f503.value = emitWireMessage(f503msg)
        changed = true
        return { ...field, value: emitWireMessage(sub) }
      }
      // 无文本字段：编辑器样本=按字段号升序插入/重建 f505{f501=text}（轮19→20 实证）
      const f505New = emitWireMessage([{ number: 501, wire: 2, value: utf8(content) }])
      if (f505) {
        f505.value = f505New
      } else {
        const at = f19msg.findIndex((child) => child.number > 505)
        f19msg.splice(at < 0 ? f19msg.length : at, 0, { number: 505, wire: 2, value: f505New })
      }
      f19.value = emitWireMessage(f19msg)
      f503.value = emitWireMessage(f503msg)
      changed = true
      return { ...field, value: emitWireMessage(sub) }
    }
    // 按钮路径
    const f43 = f503msg.find((child) => child.number === 43 && child.wire === 2)
    if (f43) {
      const f43msg = parseMessageFields(f43.value as Uint8Array)
      const f502a = f43msg?.find((child) => child.number === 502 && child.wire === 2)
      const f502amsg = f502a ? parseMessageFields(f502a.value as Uint8Array) : undefined
      const f502b = f502amsg?.find((child) => child.number === 502 && child.wire === 2)
      const f502bmsg = f502b ? parseMessageFields(f502b.value as Uint8Array) : undefined
      const f505 = f502bmsg?.find((child) => child.number === 505 && child.wire === 2)
      const f505msg = f505 ? parseMessageFields(f505.value as Uint8Array) : undefined
      const textField = f505msg?.find((child) => child.number === 501 && child.wire === 2)
      if (textField) {
        f505!.value = emitWireMessage(
          f505msg!.map((child) => (child === textField ? { ...child, value: utf8(content) } : child))
        )
        f502b!.value = emitWireMessage(f502bmsg!)
        f502a!.value = emitWireMessage(f502amsg!)
        f43.value = emitWireMessage(f43msg!)
        f503.value = emitWireMessage(f503msg)
        changed = true
        return { ...field, value: emitWireMessage(sub) }
      }
    }
    return field
  })
  if (!changed)
    throw new Error(
      '[error] UI control content path not found（该控件不是经典文本框/按钮；client-* 控件文本由容器模板定义，当前 CLI 不可写）'
    )
  return emitWireMessage(out)
}

export interface UiTextStyleOptions {
  /** 字号（f19.f502；1..512） */
  fontSize?: number
  /** 文本/内容对齐：左=移除字段，中/右=varint 1/2（文本框/输入框 f19.f503；队列内容 f68.f506） */
  align?: 'left' | 'center' | 'right'
  /** 文字颜色 '#RRGGBB'（f19.f510 varint 0xFFRRGGBB） */
  color?: string
}

type StyleMsg = { number: number; wire: number; value: number | Uint8Array }

function styleSetVarint(msg: StyleMsg[], fieldNo: number, value: number): StyleMsg[] {
  const idx = msg.findIndex((f) => f.number === fieldNo && f.wire === 0)
  if (idx >= 0) {
    msg[idx] = { ...msg[idx], value }
    return msg
  }
  const insertAt = msg.findIndex((f) => f.number > fieldNo)
  msg.splice(insertAt < 0 ? msg.length : insertAt, 0, { number: fieldNo, wire: 0, value })
  return msg
}

/** f19/f68 文本样式定点编辑（surgical patch：只重建命中的容器消息，其余字节透传）。
 * f19 容器字段：字号 502/对齐 503/颜色 510；f68（队列内容）仅对齐 506。 */
export function setUiTextStyle(record: Uint8Array, options: UiTextStyleOptions): Uint8Array {
  if (options.fontSize === undefined && options.align === undefined && options.color === undefined) {
    return record
  }
  const fields = parseMessageFields(record)
  if (!fields) throw new Error('[error] invalid UI control record')
  let changed = false
  const out = fields.map((field) => {
    if (changed || field.number !== 505 || field.wire !== 2) return field
    const sub = parseMessageFields(field.value as Uint8Array)
    if (!sub) return field
    const f503 = sub.find((child) => child.number === 503 && child.wire === 2)
    if (!f503) return field
    const f503msg = parseMessageFields(f503.value as Uint8Array)
    if (!f503msg) return field
    // f19（文本框/输入框）优先；无则 f68（消息队列内容）
    let style = f503msg.find((child) => child.number === 19 && child.wire === 2)
    let alignField = 503
    if (!style) {
      style = f503msg.find((child) => child.number === 68 && child.wire === 2)
      alignField = 506
    }
    if (!style) return field
    const msg = parseMessageFields(style.value as Uint8Array)
    if (!msg) return field
    if (options.fontSize !== undefined) {
      if (style.number === 68) throw new Error('[error] 队列内容无字号字段（样式文本字号在成员文本框上编辑）')
      if (options.fontSize < 1 || options.fontSize > 512 || !Number.isInteger(options.fontSize)) {
        throw new Error('[error] --font-size 须为 1..512 整数（编辑器上限）')
      }
      styleSetVarint(msg, 502, options.fontSize)
    }
    if (options.align !== undefined) {
      const value = options.align === 'left' ? undefined : options.align === 'center' ? 1 : 2
      const idx = msg.findIndex((f) => f.number === alignField && f.wire === 0)
      if (value === undefined) {
        if (idx >= 0) msg.splice(idx, 1)
      } else if (idx >= 0) {
        msg[idx] = { ...msg[idx], value }
      } else {
        const insertAt = msg.findIndex((f) => f.number > alignField)
        msg.splice(insertAt < 0 ? msg.length : insertAt, 0, {
          number: alignField,
          wire: 0,
          value
        })
      }
    }
    if (options.color !== undefined) {
      if (style.number === 68) throw new Error('[error] 队列内容无文字颜色（样式文本颜色在成员文本框上编辑）')
      const argb = cssColorToArgb(options.color, 1) >>> 0
      styleSetVarint(msg, 510, argb)
    }
    style.value = emitWireMessage(msg)
    f503.value = emitWireMessage(f503msg)
    changed = true
    return { ...field, value: emitWireMessage(sub) }
  })
  if (!changed) throw new Error('[error] UI control f19/f68 text-style container not found')
  return emitWireMessage(out)
}

function setUiTransform(record: Uint8Array, transform: UiTransform): Uint8Array {
  if (transform.position === undefined && transform.size === undefined) return record
  const fields = parseMessageFields(record)
  if (!fields) throw new Error('[error] invalid UI control record')
  const out = fields.map((field) => {
    if (field.number !== 505 || field.wire !== 2) return field
    const sub = parseMessageFields(field.value as Uint8Array)
    if (!sub) return field
    const f503 = sub.find((child) => child.number === 503 && child.wire === 2)
    if (!f503) return field
    const f503msg = parseMessageFields(f503.value as Uint8Array)
    if (!f503msg) return field
    const f13 = f503msg.find((child) => child.number === 13 && child.wire === 2)
    if (!f13) return field
    const f13msg = parseMessageFields(f13.value as Uint8Array)
    if (!f13msg) return field
    const f12 = f13msg.find((child) => child.number === 12 && child.wire === 2)
    if (!f12) return field
    const f12msg = parseMessageFields(f12.value as Uint8Array)
    if (!f12msg) return field
    const f501s = f12msg.filter((child) => child.number === 501 && child.wire === 2)
    if (!f501s.length) return field
    f12.value = emitWireMessage(
      f12msg.map((child) => {
        if (child.number !== 501 || child.wire !== 2) return child
        const entry = parseMessageFields(child.value as Uint8Array)
        if (!entry) return child
        const f502 = entry.find((x) => x.number === 502 && x.wire === 2)
        if (!f502) return child
        const f502msg = parseMessageFields(f502.value as Uint8Array)
        if (!f502msg) return child
        f502.value = emitWireMessage(
          f502msg.map((x) => {
            if (transform.position !== undefined && x.number === 504 && x.wire === 2) {
              // UI 位置在 wire 里是屏幕中心相对偏移；CLI 参数按编辑器绝对坐标（1600×900 设计分辨率）。
              x.value = emitVector2([
                transform.position[0] - 800,
                transform.position[1] - 450
              ])
            }
            if (transform.size !== undefined && x.number === 505 && x.wire === 2) {
              x.value = emitVector2(transform.size)
            }
            return x
          })
        )
        return { ...child, value: emitWireMessage(entry) }
      })
    )
    f13.value = emitWireMessage(f13msg)
    f503.value = emitWireMessage(f503msg)
    return { ...field, value: emitWireMessage(sub) }
  })
  return emitWireMessage(out)
}

function emitVector2(value: readonly [number, number]): Uint8Array {
  const f32 = (v: number): Uint8Array => {
    const buf = Buffer.alloc(4)
    buf.writeFloatLE(v)
    return buf
  }
  return emitWireMessage([
    { number: 501, wire: 5, value: f32(value[0]) },
    { number: 502, wire: 5, value: f32(value[1]) }
  ])
}

/** 供 ui/src create 语义层复用的定点编辑原语（单源实现，避免双份漂移） */
export function setUiControlName(record: Uint8Array, name: string): Uint8Array {
  return setUiName(record, name)
}

/** 供 ui/src create 语义层复用：位置/尺寸按编辑器绝对坐标（1600×900）换算并写回 t12 载体 */
export function setUiControlTransform(record: Uint8Array, transform: UiTransform): Uint8Array {
  return setUiTransform(record, transform)
}

/**
 * 字节级 ID 重映射：把记录原始字节中所有等于 map 键编码的 varint 片段原位替换为
 * map 值编码（与 createFloatingPage 的 remapVarintBytes 同款安全语义）。
 * 约束：from/to 必须等 varint 宽（本仓库 UI 控制 ID 均在 0x40000000..2^31 段，宽 5B；
 * 越界即报错，fail-closed）。不改动任何未知结构字节——未解码内容原样透传。
 * 供 ui/src create 候选装配复用（布局/悬浮页按钮自身 ID 与父引用重映射）。
 */
export function remapUiRecordVarints(
  record: Uint8Array,
  map: Readonly<Record<number, number>>
): Uint8Array {
  const entries = Object.entries(map)
    .map(([key, value]) => [Number(key), value] as const)
    .filter(([key, value]) => key !== value)
  if (entries.length === 0) return record
  let out = Buffer.from(record)
  for (const [from, to] of entries) {
    const fromBytes = Buffer.from(encodeVarint(from))
    const toBytes = Buffer.from(encodeVarint(to))
    if (fromBytes.length !== toBytes.length) {
      throw new Error('[error] UI ID remap requires equal varint width（目标 ID 区间越界）')
    }
    let cursor = 0
    for (;;) {
      const at = out.indexOf(fromBytes, cursor)
      if (at < 0) break
      out = Buffer.concat([
        out.subarray(0, at),
        toBytes,
        out.subarray(at + fromBytes.length)
      ])
      cursor = at + toBytes.length
    }
  }
  return out
}

function appendParentControlId(
  top: readonly WireField[],
  controlId: number,
  parentId?: number
): void {
  const root9 = top.find((field) => field.number === 9 && field.wire === 2)
  if (!root9) throw new Error('[error] root 9 not found')
  const section = parseMessageFields(root9.value as Uint8Array)
  if (!section) throw new Error('[error] invalid root 9 section')
  const index = parentId === undefined
    ? section.findIndex(
        (field) =>
          field.number === 502 &&
          field.wire === 2 &&
          Buffer.from(field.value as Uint8Array).includes(Buffer.from('默认布局', 'utf8'))
      )
    : section.findIndex(
        (field) =>
          field.number === 502 && field.wire === 2 && recordIdOf(field.value as Uint8Array) === parentId
      )
  if (index < 0) throw new Error('[error] parent (container) UI record not found: ' + String(parentId ?? '默认布局'))
  const layoutField = section[index]
  const layoutFields = parseMessageFields(layoutField.value as Uint8Array)
  if (!layoutFields) throw new Error('[error] invalid layout record')
  const f503 = layoutFields.find((field) => field.number === 503 && field.wire === 2)
  if (!f503) throw new Error('[error] layout control ID list not found')
  const ids = parsePackedVarints(f503.value as Uint8Array)
  if (!ids.includes(controlId)) ids.push(controlId)
  f503.value = encodePackedVarints(ids)
  layoutField.value = emitWireMessage(layoutFields)
  section[index] = layoutField
  root9.value = emitWireMessage(section)
}

function classifyUiControl(name: string, isTemplate: boolean): string {
  if (isTemplate) return name ? 'template' : 'container'
  if (name.includes('文本框')) return 'textbox'
  if (name.includes('交互按钮')) return 'interactive-button'
  if (name.includes('自定义按钮')) return 'custom-button'
  if (name.includes('自定义开关')) return 'custom-switch'
  if (name.includes('悬浮交互页')) return 'floating-page'
  if (name.includes('交互页关闭按钮')) return 'close-button'
  if (name.includes('小地图')) return 'minimap'
  if (name.includes('技能区')) return 'skill-area'
  if (name.includes('队伍信息')) return 'team-info'
  if (name === '') return 'container'
  return 'control'
}

export function listUiControls(bytes: Uint8Array): UiControlInfo[] {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const templateIds = new Set(root9Field501Ids(top))
  const result: UiControlInfo[] = []
  for (const record of root9Records(top)) {
    const rec = record.value as Uint8Array
    const id = recordIdOf(rec)
    if (id === undefined) continue
    const fields = parseMessageFields(rec)
    const name = fields
      ?.filter((f) => f.number === 505 && f.wire === 2)
      .map((f) => {
        const sub = parseMessageFields(f.value as Uint8Array)
        const nameField = sub?.find((x) => x.number === 12 && x.wire === 2)
        const nameMsg = nameField ? parseMessageFields(nameField.value as Uint8Array) : undefined
        const textField = nameMsg?.find((x) => x.number === 501 && x.wire === 2)
        return textField ? textOf(textField.value as Uint8Array) : ''
      })
      .find((s) => s.length > 0) ?? ''
    const layoutId = firstVarint(fields, 504) ?? 0
    result.push({ id, name, layoutId, category: classifyUiControl(name, templateIds.has(id)) })
  }
  return result
}

export function cloneUiControl(
  bytes: Uint8Array,
  sourceId: number,
  options: UiCloneOptions,
  donorBytes?: Uint8Array
): { bytes: Uint8Array; id: number } {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const donorTop = donorBytes
    ? parseMessageFields(donorBytes.slice(20, -4))
    : top
  if (!donorTop) throw new Error('[error] malformed donor GIL payload')
  const source = findRecord(donorTop, sourceId)
  if (!source) throw new Error(`[error] source UI control not found: ${sourceId}`)
  let record = source.value as Uint8Array
  record = setUiControlId(record, options.id)
  if (options.parentId !== undefined) {
    const rf = parseMessageFields(record)
    if (!rf) throw new Error('[error] invalid UI control record')
    record = emitWireMessage(
      rf.map((f) => (f.number === 504 && f.wire === 0 ? { ...f, value: options.parentId! } : f))
    )
  }
  if (options.name !== undefined) record = setUiName(record, options.name)
  if (options.content !== undefined) record = setUiContent(record, options.content)
  if (options.position !== undefined || options.size !== undefined) {
    record = setUiTransform(record, { position: options.position, size: options.size })
  }
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)!
  const section = parseMessageFields(root9.value as Uint8Array)!
  // root9 形态必须保持 `501(索引) | 502×N(记录) | 503(varint 尾标)`；
  // 直接 push 会把新记录排到 503 之后 → 编辑器判「存档已损坏」（2026-10-24 实测，同 D558 事故形态）
  const tailAt = section.findIndex((f) => f.number === 503 && f.wire === 0)
  const insertAt = tailAt >= 0 ? tailAt : section.length
  section.splice(insertAt, 0, { number: 502, wire: 2, value: record })
  root9.value = emitWireMessage(section)
  appendParentControlId(top, options.id, options.parentId)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    id: options.id
  }
}

export function updateUiControl(
  bytes: Uint8Array,
  id: number,
  options: UiUpdateOptions
): { bytes: Uint8Array; changed: string[] } {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const target = findRecord(top, id)
  if (!target) throw new Error(`[error] UI control not found: ${id}`)
  let record = target.value as Uint8Array
  const changed: string[] = []
  if (options.name !== undefined) {
    record = setUiName(record, options.name)
    changed.push('name')
  }
  if (options.content !== undefined) {
    record = setUiContent(record, options.content)
    changed.push('content')
  }
  if (options.position !== undefined || options.size !== undefined) {
    record = setUiTransform(record, { position: options.position, size: options.size })
    changed.push('transform')
  }
  if (options.textStyle !== undefined) {
    record = setUiTextStyle(record, options.textStyle)
    changed.push('text-style')
  }
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)!
  const section = parseMessageFields(root9.value as Uint8Array)!
  const index = section.findIndex(
    (field) =>
      field.number === 502 &&
      field.wire === 2 &&
      Buffer.from(field.value as Uint8Array).equals(Buffer.from(target.value as Uint8Array))
  )
  if (index < 0) throw new Error(`[error] UI control record not found: ${id}`)
  section[index] = { ...section[index], value: record }
  root9.value = emitWireMessage(section)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    changed
  }
}

function recordHasSlotMarker(record: Uint8Array, marker: number): boolean {
  return (
    parseMessageFields(record)?.some(
      (f) =>
        f.number === 502 &&
        f.wire === 2 &&
        parseMessageFields(f.value as Uint8Array)?.some(
          (x) => x.number === 502 && x.wire === 0 && x.value === marker
        )
    ) ?? false
  )
}

function root9Field501Ids(top: readonly WireField[]): number[] {
  const root9 = top.find((field) => field.number === 9 && field.wire === 2)
  if (!root9) return []
  const section = parseMessageFields(root9.value as Uint8Array)
  const f501 = section?.find((field) => field.number === 501 && field.wire === 2)
  if (!f501) return []
  return parsePackedVarints(f501.value as Uint8Array)
}

function containsVarintBytes(raw: Uint8Array, value: number): boolean {
  const needle = Buffer.from(encodeVarint(value))
  return Buffer.from(raw).includes(needle)
}

function recordParentless(record: Uint8Array): boolean {
  return parseMessageFields(record)?.some((f) => f.number === 504 && f.wire === 0) !== true
}

function rebuildTemplateInstanceList(record: Uint8Array, removedId: number): Uint8Array | undefined {
  const fields = parseMessageFields(record)
  if (!fields) return undefined
  let done = false
  const out = fields.map((field) => {
    if (done || field.number !== 502 || field.wire !== 2) return field
    const slot = parseMessageFields(field.value as Uint8Array)
    const f14 = slot?.find((x) => x.number === 14 && x.wire === 2)
    if (!f14) return field
    const m14 = parseMessageFields(f14.value as Uint8Array)
    const packed = m14?.find((x) => x.number === 501 && x.wire === 2)
    if (!packed) return field
    const ids = parsePackedVarints(packed.value as Uint8Array)
    if (!ids.includes(removedId)) return field
    const rest = ids.filter((x) => x !== removedId)
    f14.value =
      rest.length === 0
        ? new Uint8Array(0)
        : emitWireMessage([{ number: 501, wire: 2, value: encodePackedVarints(rest) }])
    field.value = emitWireMessage(slot!)
    done = true
    return field
  })
  return done ? emitWireMessage(out) : undefined
}

export interface UiDeleteResult {
  bytes: Uint8Array
  removedIds: number[]
  parentId?: number
  changed: string[]
}

/**
 * 票07：删除宿主下的控件（实例/官方单条/容器成员）。
 * 清理清单（编辑器样本）：目标记录 + 其私有素材树（组 parentless + 成员）+ 宿主 f503 成员列表 +
 * 模板 type4 f14 backref（轮14）；顶层索引=parentless 物理序重建（删除后）。
 * fail-closed：无宿主（模板/布局/容器本体）删除无样本 → 拒绝。
 */
export function deleteUiControl(
  bytes: Uint8Array,
  id: number,
  opts?: { orphanOk?: boolean }
): UiDeleteResult {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const target = findRecord(top, id)
  if (!target) throw new Error(`[error] UI control not found: ${id}`)
  const targetFields = parseMessageFields(target.value as Uint8Array)
  const parentId = firstVarint(targetFields, 504)
  if (parentId === undefined && !opts?.orphanOk) {
    throw new Error(
      '[error] 无宿主记录（模板/布局/容器本体）删除无样本——fail-closed；确认为孤儿记录请加 --orphan-ok'
    )
  }
  const all = root9Records(top)
  const childrenOf = (g: number): number[] =>
    all
      .filter((r) => firstVarint(parseMessageFields(r.value as Uint8Array), 504) === g)
      .map((r) => recordIdOf(r.value as Uint8Array) as number)
  // 私有素材树：parentless 素材组（槽标记 5/55 系，排除家族 3/4/6）、非目标祖先、目标字节内引用
  const removed = new Set<number>([id])
  for (const r of all) {
    const gid = recordIdOf(r.value as Uint8Array)
    if (gid === undefined || gid === id) continue
    const raw = r.value as Uint8Array
    if (!recordParentless(raw)) continue
    if (recordHasSlotMarker(raw, 3) || recordHasSlotMarker(raw, 4) || recordHasSlotMarker(raw, 6)) {
      continue
    }
    const members = childrenOf(gid)
    if (members.includes(id)) continue // 祖先（宿主容器/布局）不是私有树
    if (containsVarintBytes(target.value as Uint8Array, gid)) {
      removed.add(gid)
      for (const m of members) removed.add(m)
    }
  }
  const changed: string[] = []
  const section = parseMessageFields(top.find((f) => f.number === 9 && f.wire === 2)!.value as Uint8Array)!
  const outFields: WireField[] = []
  for (const field of section) {
    if (field.number !== 502 || field.wire !== 2) {
      outFields.push(field)
      continue
    }
    const rid = recordIdOf(field.value as Uint8Array)
    if (rid === undefined) {
      outFields.push(field)
      continue
    }
    if (removed.has(rid)) {
      changed.push(`removed:${rid}`)
      continue
    }
    let value = field.value as Uint8Array
    if (rid === parentId) {
      // 宿主成员列表收缩
      const recFields = parseMessageFields(value)
      const listField = recFields?.find((f) => f.number === 503 && f.wire === 2)
      if (listField) {
        const ids = parsePackedVarints(listField.value as Uint8Array)
        if (ids.includes(id)) {
          const rest = ids.filter((x) => x !== id)
          if (rest.length === 0) {
            // 空列表不留残字段（否则 create→delete 往返多出 3B；客户端容器节点空 children 即此形态）
            const at = recFields!.indexOf(listField)
            if (at >= 0) recFields!.splice(at, 1)
          } else {
            listField.value = encodePackedVarints(rest)
          }
          value = emitWireMessage(recFields!)
          changed.push(`host-members:${rid}`)
        }
      }
    }
    const tpl = rebuildTemplateInstanceList(value, id)
    if (tpl !== undefined) {
      value = tpl
      changed.push(`template-backref:${rid}`)
    }
    outFields.push({ number: 502, wire: 2, value })
  }
  // 顶层索引 = parentless 物理序重建
  const indexField = outFields.find((f) => f.number === 501 && f.wire === 2)
  if (!indexField) throw new Error('[error] 顶层索引缺失')
  const idx: number[] = []
  for (const f of outFields) {
    if (f.number !== 502 || f.wire !== 2) continue
    const raw = f.value as Uint8Array
    if (recordParentless(raw)) {
      const rid = recordIdOf(raw)
      if (rid !== undefined) idx.push(rid)
    }
  }
  indexField.value = encodePackedVarints(idx)
  top.find((f) => f.number === 9 && f.wire === 2)!.value = emitWireMessage(outFields)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    removedIds: [...removed],
    parentId,
    changed
  }
}

/** t42 组件（f505 f502=42）→ f503 → f36 → f501 packed = 悬浮页容器引用列表（与 ui/src/record.ts extractContainerRefs 同路径） */
function recordContainerRefs(record: Uint8Array): number[] {
  const fields = parseMessageFields(record)
  if (!fields) return []
  for (const f of fields) {
    if (f.number !== 505 || f.wire !== 2) continue
    const comp = parseMessageFields(f.value as Uint8Array)
    if (!comp) continue
    if (!comp.some((x) => x.number === 502 && x.wire === 0 && x.value === 42)) continue
    const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
    const f503m = f503 ? parseMessageFields(f503.value as Uint8Array) : undefined
    const f36 = f503m?.find((x) => x.number === 36 && x.wire === 2)
    const f36m = f36 ? parseMessageFields(f36.value as Uint8Array) : undefined
    const f501 = f36m?.find((x) => x.number === 501 && x.wire === 2)
    return f501 ? parsePackedVarints(f501.value as Uint8Array) : []
  }
  return []
}

export interface FloatingPageDeleteResult {
  bytes: Uint8Array
  entityId: number
  removedIds: number[]
  /** t42 引用指向不存在记录（悬空引用随实体删除，仅报告） */
  danglingContainerRefs: number[]
  /** 宿主容器：收缩保留（真库 1840）；空后连带删除的记 host-removed */
  hostIds: number[]
  changed: string[]
}

/**
 * 删除悬浮交互页整族（轮24/25/26/33 模型 + 轮3/14/65 清理件数归纳）：
 * 实体 + t42 引用的全部容器（含成员控件递归 + 控件私有素材组树）+ 宿主容器收缩
 * （假容器清空且 parentless 且非真库 1840 → 连带删除）+ 顶层索引 parentless 物理序重建。
 * t42 悬空引用（指向不存在记录）只报告不视为失败——随实体删除自然消失。
 */
export function deleteFloatingPageFamily(
  bytes: Uint8Array,
  id: number
): FloatingPageDeleteResult {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const target = findRecord(top, id)
  if (!target) throw new Error(`[error] UI record not found: ${id}`)
  const targetRaw = target.value as Uint8Array
  const targetFields = parseMessageFields(targetRaw)
  const isFloatingPage = (targetFields ?? []).some((f) => {
    if (f.number !== 505 || f.wire !== 2) return false
    const comp = parseMessageFields(f.value as Uint8Array)
    return comp?.some((x) => x.number === 502 && x.wire === 0 && x.value === 44) === true
  })
  if (!isFloatingPage) {
    throw new Error(`[error] ${id} 不是悬浮交互页（无 t44 kind 组件）——单控件删除走 delete <id>`)
  }
  const all = root9Records(top)
  const byId = new Map<number, WireField>()
  for (const r of all) {
    const rid = recordIdOf(r.value as Uint8Array)
    if (rid !== undefined) byId.set(rid, r)
  }
  const rawOf = (rid: number): Uint8Array | undefined =>
    byId.get(rid)?.value as Uint8Array | undefined
  const memberIdsOf = (raw: Uint8Array): number[] => {
    const fs = parseMessageFields(raw)
    const list = fs?.find((f) => f.number === 503 && f.wire === 2)
    return list ? parsePackedVarints(list.value as Uint8Array) : []
  }
  const childrenOf = (g: number): number[] =>
    all
      .filter((r) => firstVarint(parseMessageFields(r.value as Uint8Array), 504) === g)
      .map((r) => recordIdOf(r.value as Uint8Array) as number)

  const removed = new Set<number>([id])
  const dangling: number[] = []
  const changed: string[] = []
  const hostIds: number[] = []

  // 控件：自身 + 私有素材组树（parentless 且槽标记 55 且被控件字节引用 → 组+组成员）
  const collectControl = (raw: Uint8Array): void => {
    const rid = recordIdOf(raw)
    if (rid === undefined) return
    removed.add(rid)
    for (const r of all) {
      const gid = recordIdOf(r.value as Uint8Array)
      if (gid === undefined || removed.has(gid)) continue
      const gRaw = r.value as Uint8Array
      if (!recordParentless(gRaw)) continue
      if (recordHasSlotMarker(gRaw, 55) && containsVarintBytes(raw, gid)) {
        removed.add(gid)
        for (const m of memberIdsOf(gRaw)) removed.add(m)
        for (const c of childrenOf(gid)) removed.add(c)
      }
    }
    for (const c of childrenOf(rid)) {
      if (removed.has(c)) continue
      const cRaw = rawOf(c)
      if (cRaw) collectControl(cRaw)
    }
  }
  // 容器：自身 + f503 成员递归（成员缺失=悬空，报告）
  const collectContainer = (cRaw: Uint8Array): void => {
    const cid = recordIdOf(cRaw)
    if (cid === undefined || removed.has(cid)) return
    removed.add(cid)
    for (const m of memberIdsOf(cRaw)) {
      const mRaw = rawOf(m)
      if (!mRaw) {
        dangling.push(m)
        continue
      }
      collectControl(mRaw)
    }
    for (const c of childrenOf(cid)) {
      if (removed.has(c)) continue
      const ccRaw = rawOf(c)
      if (ccRaw) collectContainer(ccRaw)
    }
  }
  for (const ref of recordContainerRefs(targetRaw)) {
    const cRaw = rawOf(ref)
    if (!cRaw) {
      dangling.push(ref)
      continue
    }
    collectContainer(cRaw)
  }

  // 宿主容器：实体在其 f503 → 收缩；假容器清空且 parentless 且非真库 → 连带删除
  const hostId = firstVarint(targetFields!, 504)
  if (hostId !== undefined && !removed.has(hostId)) {
    const hostRaw = rawOf(hostId)
    if (hostRaw && memberIdsOf(hostRaw).includes(id)) {
      const rest = memberIdsOf(hostRaw).filter((x) => x !== id)
      if (hostId !== 1073741840 && rest.length === 0 && recordParentless(hostRaw)) {
        removed.add(hostId)
        changed.push(`host-removed:${hostId}`)
      } else {
        hostIds.push(hostId)
      }
    }
  }

  const section = parseMessageFields(
    top.find((f) => f.number === 9 && f.wire === 2)!.value as Uint8Array
  )!
  const outFields: WireField[] = []
  for (const field of section) {
    if (field.number !== 502 || field.wire !== 2) {
      outFields.push(field)
      continue
    }
    const rid = recordIdOf(field.value as Uint8Array)
    if (rid === undefined) {
      outFields.push(field)
      continue
    }
    if (removed.has(rid)) {
      changed.push(`removed:${rid}`)
      continue
    }
    let value = field.value as Uint8Array
    if (hostIds.includes(rid)) {
      const recFields = parseMessageFields(value)
      const listField = recFields?.find((f) => f.number === 503 && f.wire === 2)
      if (listField) {
        const ids = parsePackedVarints(listField.value as Uint8Array)
        if (ids.includes(id)) {
          const rest = ids.filter((x) => x !== id)
          if (rest.length === 0) {
            // 空列表不留残字段（否则 create→delete 往返多出 3B；客户端容器节点空 children 即此形态）
            const at = recFields!.indexOf(listField)
            if (at >= 0) recFields!.splice(at, 1)
          } else {
            listField.value = encodePackedVarints(rest)
          }
          value = emitWireMessage(recFields!)
          changed.push(`host-members:${rid}`)
        }
      }
    }
    const tpl = rebuildTemplateInstanceList(value, id)
    if (tpl !== undefined) {
      value = tpl
      changed.push(`template-backref:${rid}`)
    }
    outFields.push({ number: 502, wire: 2, value })
  }
  // 顶层索引 = parentless 物理序重建
  const indexField = outFields.find((f) => f.number === 501 && f.wire === 2)
  if (!indexField) throw new Error('[error] 顶层索引缺失')
  const idx: number[] = []
  for (const f of outFields) {
    if (f.number !== 502 || f.wire !== 2) continue
    const raw = f.value as Uint8Array
    if (recordParentless(raw)) {
      const rid = recordIdOf(raw)
      if (rid !== undefined) idx.push(rid)
    }
  }
  indexField.value = encodePackedVarints(idx)
  top.find((f) => f.number === 9 && f.wire === 2)!.value = emitWireMessage(outFields)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    entityId: id,
    removedIds: [...removed],
    danglingContainerRefs: dangling,
    hostIds,
    changed
  }
}

export function listTemplates(bytes: Uint8Array): UiControlInfo[] {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const templateIds = new Set(root9Field501Ids(top))
  return root9Records(top)
    .map((field) => {
      const rec = field.value as Uint8Array
      const id = recordIdOf(rec)
      if (id === undefined || !templateIds.has(id)) return undefined
      const fields = parseMessageFields(rec)
      const name =
        fields
          ?.filter((f) => f.number === 505 && f.wire === 2)
          .map((f) => {
            const sub = parseMessageFields(f.value as Uint8Array)
            const nameField = sub?.find((x) => x.number === 12 && x.wire === 2)
            const nameMsg = nameField ? parseMessageFields(nameField.value as Uint8Array) : undefined
            const textField = nameMsg?.find((x) => x.number === 501 && x.wire === 2)
            return textField ? textOf(textField.value as Uint8Array) : ''
          })
          .find((s) => s.length > 0) ?? ''
      return { id, name, layoutId: firstVarint(fields, 504) ?? 0, category: 'template' }
    })
    .filter((x): x is UiControlInfo => x !== undefined && x.name !== '')
}


/** 记录内某层第一个 varint 字段值 */
function firstVarintIn(fields: readonly WireField[], number: number): number | undefined {
  const hit = fields.find((f) => f.number === number && f.wire === 0)
  return hit ? (hit.value as number) : undefined
}

/** 顶层 502 族描述符（族类型 = 内层 501）在记录中的位置 */
function familyAt(fields: readonly WireField[], type: number): { index: number; nested: WireField[] } | undefined {
  for (let i = 0; i < fields.length; i += 1) {
    const field = fields[i]
    if (field.number !== 502 || field.wire !== 2) continue
    const nested = parseWireMessage(field.value as Uint8Array)
    if (!nested) continue
    if (firstVarintIn(nested, 501) === type) return { index: i, nested }
  }
  return undefined
}

/** 图中下一个模板序号（族2 描述符 f12{f501} 的最大值 + 1） */
function nextTemplateSeqInMap(bytes: Uint8Array): number {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) return 1
  const root9 = top.find((field) => field.number === 9 && field.wire === 2)
  if (!root9) return 1
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) return 1
  let max = 0
  for (const field of section) {
    if (field.number !== 502 || field.wire !== 2) continue
    const fields = parseWireMessage(field.value as Uint8Array)
    if (!fields) continue
    const family = familyAt(fields, 2)
    if (!family) continue
    const wrap = family.nested.find((x) => x.number === 12 && x.wire === 2)
    const inner = wrap ? parseWireMessage(wrap.value as Uint8Array) : undefined
    const seq = inner ? firstVarintIn(inner, 501) : undefined
    if (seq !== undefined && seq > max) max = seq
  }
  return max + 1
}

const FAMILY_SELF = { number: 502, wire: 2 as const }
const wrappedRef = (number: number, ref: number): WireField => ({
  number,
  wire: 2,
  value: emitWireMessage([{ number: 501, wire: 0, value: ref }]),
})

/**
 * 把顶层模板记录补成编辑器同款三件族描述（族1 自引用 / 族2 模板序号 / 族4 模板族）：
 * 只有族1 的记录虽然进了 root9 索引、CLI 也认，但编辑器保存时因「不是族4 模板」被整条丢弃
 * （2026-12-02 中国象棋 1073741846 第三次事故：模板 2510-2512 保存后消失）。
 * 参照样本：1073741834/1844/1845 的存活模板记录都是族1+族2+族4。
 */
function asTopLevelTemplateRecord(record: Uint8Array, id: number, seq: number): Uint8Array {
  const fields = parseWireMessage(record)
  if (!fields) throw new Error('[error] 模板记录解析失败')
  const kept = fields.filter((field) => {
    if (field.number !== 502 || field.wire !== 2) return true
    const nested = parseWireMessage(field.value as Uint8Array)
    if (!nested) return true
    const type = firstVarintIn(nested, 501)
    return type !== 1 && type !== 2 && type !== 4
  })
  const family1: WireField = {
    ...FAMILY_SELF,
    value: emitWireMessage([wrappedRef(11, id), { number: 501, wire: 0, value: 1 }, { number: 502, wire: 0, value: 5 }]),
  }
  const family2: WireField = {
    ...FAMILY_SELF,
    value: emitWireMessage([wrappedRef(12, seq), { number: 501, wire: 0, value: 2 }, { number: 502, wire: 0, value: 6 }]),
  }
  const family4: WireField = {
    ...FAMILY_SELF,
    value: emitWireMessage([
      { number: 14, wire: 2, value: new Uint8Array(0) },
      { number: 501, wire: 0, value: 4 },
      { number: 502, wire: 0, value: 4 },
    ]),
  }
  const idAt = kept.findIndex((f) => f.number === 501 && f.wire === 0)
  const at = idAt >= 0 ? idAt + 1 : 0
  const out = [...kept.slice(0, at), family1, family2, family4, ...kept.slice(at)]
  const check = parseWireMessage(emitWireMessage(out))
  if (!check || !familyAt(check, 4) || !familyAt(check, 2) || !familyAt(check, 1)) {
    throw new Error('[error] 顶层模板缺少族1/2/4 描述（编辑器保存会丢弃）')
  }
  return emitWireMessage(out)
}

export function cloneTemplate(
  bytes: Uint8Array,
  sourceId: number,
  options: UiCloneOptions,
  donorBytes?: Uint8Array
): { bytes: Uint8Array; id: number } {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const donorTop = donorBytes ? parseMessageFields(donorBytes.slice(20, -4)) : top
  if (!donorTop) throw new Error('[error] malformed donor GIL payload')
  const source = findRecord(donorTop, sourceId)
  if (!source) throw new Error(`[error] source template not found: ${sourceId}`)
  let record = source.value as Uint8Array
  record = setUiControlId(record, options.id)
  // --top-level：必须补成编辑器同款三件族描述，否则编辑器保存时按「不是模板」整条丢弃
  if (options.parentId === 0) record = asTopLevelTemplateRecord(record, options.id, nextTemplateSeqInMap(bytes))
  if (options.parentId !== undefined) {
    const rf = parseMessageFields(record)
    if (!rf) throw new Error('[error] invalid UI control record')
    // parentId === 0 ⇒ 建成**顶层模板**（实测：cell / 客户端控件容器_1 / 容器节点 这些顶层模板记录
    // 根本没有 f504；f504 语义是"我挂在哪个容器节点下" ⇒ 顶层必须删掉该字段，不能写 0）
    record =
      options.parentId === 0
        ? emitWireMessage(rf.filter((f) => !(f.number === 504 && f.wire === 0)))
        : emitWireMessage(
            rf.map((f) => (f.number === 504 && f.wire === 0 ? { ...f, value: options.parentId! } : f))
          )
  }
  if (options.name !== undefined) record = setUiName(record, options.name)
  if (options.content !== undefined) record = setUiContent(record, options.content)
  if (options.position !== undefined || options.size !== undefined) {
    record = setUiTransform(record, { position: options.position, size: options.size })
  }
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)!
  const section = parseMessageFields(root9.value as Uint8Array)!
  // root9 恒为 `501(索引) | 502×N(记录) | 503(varint 尾标)`：新记录必须插在 503 之前，
  // 否则 guard 报「末字段应为 (503,varint)，实际 (502,bytes)」、编辑器判存档已损坏（2026-10-23/24 两次事故）
  const tailAt = section.findIndex((f) => f.number === 503 && f.wire === 0)
  section.splice(tailAt >= 0 ? tailAt : section.length, 0, { number: 502, wire: 2, value: record })
  root9.value = emitWireMessage(section)
  // prepend to field501 packed template list
  const f501 = section.find((field) => field.number === 501 && field.wire === 2)
  if (!f501) throw new Error('[error] template list (root9 field 501) not found')
  const ids = parsePackedVarints(f501.value as Uint8Array)
  if (!ids.includes(options.id)) ids.unshift(options.id)
  f501.value = encodePackedVarints(ids)
  root9.value = emitWireMessage(section)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    id: options.id
  }
}

// 内置 UI 控件模板（真实编辑器样本，2026-08-17/18 提取自 1073741893）
const BUILTIN_TEXTBOX_TEMPLATE =
  'a81f9380808004b21f0f5a07a81f9380808004a81f01b01f05c01f8180808004ca1f14620caa1f09e69687e69cace6a186a81f02b01f0fca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a10011808209380808004ca1fa7035a056200a81f02a81f01b01f0cba1f96036afd0262f702aa1f57b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000c842b51f00002042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f01b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000c842b51f00002042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f02b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000c842b51f00002042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f03b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000c842b51f00002042d21f0cad1f0000003fb51f0000003fe21f00b01f03c01f01a81f02a81f04b01f0cb81f01c21f0a10011808209380808004ca1f509a0100a81f09b01f19ba1f449a012bb01f14ca1f09aa1f06e4bda0e5a5bdd81f0cf01fffffffff0ff81fffffff078020e6f10f9820b3e6cc9903a81f0ab01f19b81f01c21f0a10011808209380808004'
const BUILTIN_INTERACTIVE_BUTTON_TEMPLATE =
  'a81f9480808004b21f0f5a07a81f9480808004a81f01b01f05c01f8180808004ca1f17620faa1f0ce4baa4e4ba92e68c89e992aea81f02b01f0fca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a10011808209480808004ca1fa7035a056200a81f02a81f01b01f0cba1f96036afd0262f702aa1f57b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00008042b51f00008042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f01b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000c842b51f0000c842d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f02b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00008042b51f00008042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f03b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00008042b51f00008042d21f0cad1f0000003fb51f0000003fe21f00b01f01c01f01a81f02a81f04b01f0cb81f01c21f0a10011808209480808004ca1f598a0100a81f07b01f16ba1f4d820134a81f01b01f01b81f02c01f914eea1f0ca81fffffffffffffffffff01f81f0182200ca81fffffffffffffffffff0188201b902001a81f07b01f16b81f01c21f0a10011808209480808004'
const BUILTIN_CUSTOM_BUTTON_TEMPLATE =
  'a81f9580808004b21f0f5a07a81f9580808004a81f01b01f05c01f8180808004ca1f1a6212aa1f0fe887aae5ae9ae4b989e68c89e992aea81f02b01f0fca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a10011808209580808004ca1fd7035a056200a81f02a81f01b01f0cba1fc6036aad0362a703aa1f63b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1f01002f44b51f0000d4c3ca1f0cad1f04008c43b51f00005042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f01b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1f01002f44b51f0000d4c3ca1f0cad1f04008c43b51f00005042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f02b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1f01002f44b51f0000d4c3ca1f0cad1f04008c43b51f00005042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f03b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1f01002f44b51f0000d4c3ca1f0cad1f04008c43b51f00005042d21f0cad1f0000003fb51f0000003fe21f00b01f0cc01f01a81f02a81f04b01f0cb81f01c21f0a10011808209580808004ca1f5ae20200a81f23b01f34ba1f4ee20235a81f1fb01f01b81fc88d03c01f02da1f0ca81fffffffffffffffffff01e21f06b51f0000d0c1ea1f06b51f0000d0c1f01f3cf81f01a81f24b01f34b81f01c21f0a10011808209580808004ca1f31ea0200a81f25b01f36ba1f25ea020ca81f01b01f01c21f00ca1f00a81f26b01f36b81f01c21f0a10011808209580808004ca1f9302da0200a81f21b01f32ba1f8602da02ec01b21f38aa1f12a81f01b01f899506b81fffffffff0fc01f01b21f1ba81f01b01f14ca1f0faa1f0ce69687e69cace58685e5aeb9d01f01b81fe1a712ba1fa801aa1f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00b21f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00ba1f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00c21f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00c01fe6f10fa81f22b01f32b81f01c21f0a10011808209580808004'
const BUILTIN_LAYOUT_TEMPLATE =
  'a81f8180808004b21f247a00a81f05b01f07ba1f198a0100a81f08b01f07b81f01c21f0a10011808208180808004b21f0f5a07a81f8180808004a81f01b01f05ba1f55828080800483808080048480808004858080800486808080048780808004888080800489808080048a808080048b808080048c808080048d808080048e808080048f80808004938080800494808080049580808004ca1f17620faa1f0ce9bb98e8aea4e5b883e5b180a81f02b01f0fca1f2d5a055a00a81f01a81f01b01f0bba1f1d6a055a00a81f01a81f04b01f0bb81f01c21f0a10011808208180808004'

export type UiCreateType = 'textbox' | 'interactive-button' | 'custom-button' | 'floating-page'

export type UiCreateOptions = UiCloneOptions & {
  type: UiCreateType
}

function builtinTemplate(type: UiCreateType): Uint8Array {
  if (type === 'textbox') return Buffer.from(BUILTIN_TEXTBOX_TEMPLATE, 'hex')
  if (type === 'interactive-button') return Buffer.from(BUILTIN_INTERACTIVE_BUTTON_TEMPLATE, 'hex')
  return Buffer.from(BUILTIN_CUSTOM_BUTTON_TEMPLATE, 'hex')
}

function bootstrapRoot9WithLayout(top: WireField[], controlId: number): WireField[] {
  const layoutTemplate = Buffer.from(BUILTIN_LAYOUT_TEMPLATE, 'hex')
  const layoutFields = parseMessageFields(layoutTemplate)
  if (!layoutFields) throw new Error('[error] invalid layout template')
  const f503 = layoutFields.find((f) => f.number === 503 && f.wire === 2)
  if (!f503) throw new Error('[error] layout template missing 503')
  f503.value = encodePackedVarints([controlId])
  const layout = emitWireMessage(layoutFields)
  const section = emitWireMessage([
    { number: 501, wire: 2, value: encodePackedVarints([1073741825]) },
    { number: 502, wire: 2, value: layout }
  ])
  top.push({ number: 9, wire: 2, value: section })
  return top
}

export function createUiControl(
  bytes: Uint8Array,
  options: UiCreateOptions
): { bytes: Uint8Array; id: number } {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  let record = builtinTemplate(options.type)
  record = setUiControlId(record, options.id)
  if (options.name !== undefined) record = setUiName(record, options.name)
  if (options.content !== undefined) record = setUiContent(record, options.content)
  if (options.position !== undefined || options.size !== undefined) {
    record = setUiTransform(record, { position: options.position, size: options.size })
  }
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) {
    bootstrapRoot9WithLayout(top, options.id)
  }
  const root9Field = top.find((f) => f.number === 9 && f.wire === 2)!
  const section = parseMessageFields(root9Field.value as Uint8Array)!
  const tailAt2 = section.findIndex((f) => f.number === 503 && f.wire === 0)
  section.splice(tailAt2 >= 0 ? tailAt2 : section.length, 0, { number: 502, wire: 2, value: record })
  root9Field.value = emitWireMessage(section)
  appendParentControlId(top, options.id, undefined)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    id: options.id
  }
}

// 内置图片控件模板（官方预制「图片」控件，真实编辑器样本，2026-08-22 提取自 1073741954）
// 结构：f501=控件ID + f502[type5]自标识 + f504=布局ID + f505[type15 name=图片]
//       + f505[type23] + f505[type12]载体(transform) + f505[type38]图片源(引用素材)
const BUILTIN_IMAGE_CONTROL_TEMPLATE =
  'a81f8281808004b21f0f5a07a81f8281808004a81f01b01f05c01f8180808004ca1f116209aa1f06e59bbee78987a81f02b01f0fca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a10011808208281808004ca1fa7035a056200a81f02a81f01b01f0cba1f96036afd0262f702aa1f57b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000a042b51f0000a042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f01b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000a042b51f0000a042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f02b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000a042b51f0000a042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f03b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f0000a042b51f0000a042d21f0cad1f0000003fb51f0000003fe21f00b01f09c01f01a81f02a81f04b01f0cb81f01c21f0a10011808208281808004ca1f47fa0100a81f15b01f26ba1f3bfa01221a0ca81fffffffffffffffffff0120ffffffff0f320a1001180820c5808080045200a81f16b01f26b81f01c21f0a10011808208281808004'

/** 图片控件模板里的 ID 常量（提取自真实样本 1073741954） */
const IMAGE_TEMPLATE_SELF_ID = 1073741954
const IMAGE_TEMPLATE_LAYOUT_ID = 1073741825
const IMAGE_TEMPLATE_ASSET_ID = 1073741893

/**
 * 递归替换消息树里所有等于 from 的 varint 值为 to。
 * 用于图片控件模板的 ID 重映射（自身 ID / 布局 ID / 素材 ID 都按值替换）。
 */
function replaceAllVarints(fields: WireField[], from: number, to: number): void {
  for (const f of fields) {
    if (f.wire === 0 && f.value === from) {
      f.value = to
    } else if (f.wire === 2) {
      const sub = parseWireMessage(f.value as Uint8Array)
      if (sub) {
        replaceAllVarints(sub, from, to)
        f.value = emitWireMessage(sub)
      }
    }
  }
}

/** 把控件 ID 追加进指定布局记录（按 ID 定位）的 f503 packed 列表。 */
function appendToLayoutById(top: WireField[], layoutId: number, controlId: number): void {
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root 9 not found')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] invalid root 9 section')
  const layoutField = section.find((f) => {
    if (f.number !== 502 || f.wire !== 2) return false
    const m = parseWireMessage(f.value as Uint8Array)
    return m?.find((x) => x.number === 501 && x.wire === 0)?.value === layoutId
  })
  if (!layoutField) throw new Error(`[error] 布局记录 ${layoutId} 不存在`)
  const layoutFields = parseWireMessage(layoutField.value as Uint8Array)
  if (!layoutFields) throw new Error('[error] invalid layout record')
  const f503 = layoutFields.find((f) => f.number === 503 && f.wire === 2)
  if (!f503) throw new Error('[error] layout control ID list (f503) not found')
  const ids = parsePackedVarints(f503.value as Uint8Array)
  if (!ids.includes(controlId)) ids.push(controlId)
  f503.value = encodePackedVarints(ids)
  layoutField.value = emitWireMessage(layoutFields)
  root9.value = emitWireMessage(section)
}

export type UiImageControlOptions = UiCloneOptions & {
  /** 素材索引 ID（= 素材库容器 ID，0x40000000+ 段） */
  assetId: number
  /** 目标布局 ID（默认 1073741825 默认布局） */
  layoutId?: number
}

/**
 * 创建官方预制「图片控件」，引用指定素材（素材索引 ID = 素材库容器 ID）。
 * 单条记录（f502[type5]），直接注册进目标布局的 f503 packed 列表。
 * 图片源引用素材路径：f505[f502=38].f503.f31.f6.f4 = 素材 ID。
 */
export function createUiImageControl(
  bytes: Uint8Array,
  options: UiImageControlOptions
): { bytes: Uint8Array; id: number } {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')

  const layoutId = options.layoutId ?? IMAGE_TEMPLATE_LAYOUT_ID
  let record = Buffer.from(BUILTIN_IMAGE_CONTROL_TEMPLATE, 'hex')
  const fields = parseWireMessage(record)
  if (!fields) throw new Error('[error] invalid image control template')

  // ID 重映射：自身 ID → 新 ID；布局 ID → 目标布局；素材 ID → 目标素材
  replaceAllVarints(fields, IMAGE_TEMPLATE_SELF_ID, options.id)
  replaceAllVarints(fields, IMAGE_TEMPLATE_LAYOUT_ID, layoutId)
  replaceAllVarints(fields, IMAGE_TEMPLATE_ASSET_ID, options.assetId)
  record = Buffer.from(emitWireMessage(fields))

  // 名字 / 位置 / 尺寸（复用现有 setter）
  if (options.name !== undefined) record = Buffer.from(setUiName(record, options.name))
  if (options.position !== undefined || options.size !== undefined) {
    record = Buffer.from(setUiTransform(record, { position: options.position, size: options.size }))
  }

  // 注册进 root9 + 布局 f503 packed 列表
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失（地图无 UI 段）')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')
  section.push({ number: 502, wire: 2, value: record })
  root9.value = emitWireMessage(section)

  // 追加进目标布局的 f503 packed 列表
  appendToLayoutById(top, layoutId, options.id)

  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    id: options.id
  }
}

// ============ UI 三层资源管理（素材 / 控件模板 / 布局控件）============
// 分类依据：root9 502 记录 f502 子记录的 type 码（真实差分闭合 2026-08-23）
//   布局 type7 | 素材容器 type55 | 素材组 type5+6 | 模板 type4 | 实例 type3 | 官方预制 type5 单条

export type UiRecordKind =
  | 'layout'
  | 'asset'
  | 'asset-group'
  | 'template'
  | 'instance'
  | 'official'
  | 'unknown'

export interface UiRecordInfo {
  id: number
  name: string
  kind: UiRecordKind
  parentId: number | null
}

/** 提取记录 f502 子记录里的 type 码集合 */
function f502TypeCodes(m: readonly WireField[]): number[] {
  const types: number[] = []
  for (const x of m) {
    if (x.number !== 502 || x.wire !== 2) continue
    const xm = parseWireMessage(x.value as Uint8Array)
    if (!xm) continue
    const t = xm.find((y) => y.number === 502 && y.wire === 0)?.value
    if (typeof t === 'number') types.push(t)
  }
  return types
}

export function classifyUiRecord(m: readonly WireField[]): UiRecordKind {
  const types = f502TypeCodes(m)
  if (types.includes(7)) return 'layout'
  if (types.includes(55)) return 'asset'
  if (types.includes(3)) return 'instance'
  if (types.includes(4)) return 'template'
  if (types.includes(6)) return 'asset-group'
  if (types.includes(5)) return 'official'
  return 'unknown'
}

/** 提取记录名字（f505 里 12→501 字符串） */
function recordNameOf(m: readonly WireField[]): string {
  for (const f of m) {
    if (f.number !== 505 || f.wire !== 2) continue
    const sub = parseWireMessage(f.value as Uint8Array)
    if (!sub) continue
    const t12 = sub.find((x) => x.number === 12 && x.wire === 2)
    if (!t12) continue
    const t12m = parseWireMessage(t12.value as Uint8Array)
    const s = t12m?.find((x) => x.number === 501 && x.wire === 2)
    if (s) return textOf(s.value as Uint8Array)
  }
  return ''
}

/** 列出 root9 全部 502 记录并按三层分类 */
export function listUiRecords(bytes: Uint8Array): UiRecordInfo[] {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const out: UiRecordInfo[] = []
  for (const f of root9Records(top)) {
    const rec = f.value as Uint8Array
    const m = parseWireMessage(rec)
    if (!m) continue
    const id = m.find((x) => x.number === 501 && x.wire === 0)?.value
    if (typeof id !== 'number') continue
    const parentId = m.find((x) => x.number === 504 && x.wire === 0)?.value as number | undefined
    out.push({ id, name: recordNameOf(m), kind: classifyUiRecord(m), parentId: parentId ?? null })
  }
  return out
}

/** 按 ID 找记录字段（root9 502 field） */
function findRecordField(top: readonly WireField[], id: number): WireField | undefined {
  return root9Records(top).find((f) => recordIdOf(f.value as Uint8Array) === id)
}

/** 从某记录的 f503 packed 列表移除一个 ID（就地改 value） */
function removeFromPackedList(owner: WireField[], listFieldNumber: number, targetId: number): boolean {
  const list = owner.find((x) => x.number === listFieldNumber && x.wire === 2)
  if (!list) return false
  const ids = parsePackedVarints(list.value as Uint8Array)
  const next = ids.filter((id) => id !== targetId)
  if (next.length === ids.length) return false
  list.value = encodePackedVarints(next)
  return true
}

/** 从 root9 section 按 ID 删除一条 502 记录 */
function removeRecordFromSection(section: WireField[], id: number): boolean {
  const before = section.length
  const next = section.filter((f) => {
    if (f.number !== 502 || f.wire !== 2) return true
    return recordIdOf(f.value as Uint8Array) !== id
  })
  section.length = 0
  section.push(...next)
  return next.length < before
}

// ============ 三层删除 ============

/** 读容器记录 502{13/14} 链接的配对 ID（13=分类副本→顶层，14=顶层→分类副本） */
function containerPairLink(m: readonly WireField[], linkNumber: 13 | 14): number | undefined {
  for (const f of m) {
    if (f.number !== 502 || f.wire !== 2) continue
    const im = parseWireMessage(f.value as Uint8Array)
    if (!im) continue
    for (const link of im) {
      if (link.number !== linkNumber || link.wire !== 2) continue
      const lm = parseWireMessage(link.value as Uint8Array)
      if (!lm) continue
      const inner = lm.find((x) => x.number === 501)
      if (inner?.wire === 2) {
        const r = readVarint(inner.value as Uint8Array, 0)
        if (r) return r.value
      } else if (inner?.wire === 0) {
        return inner.value as number
      }
    }
  }
  return undefined
}

/** 读模板记录 f502[type4].f14.f501 的 packed 实例 ID 列表 */
function templateInstanceIds(m: readonly WireField[]): number[] {
  for (const f of m) {
    if (f.number !== 502 || f.wire !== 2) continue
    const im = parseWireMessage(f.value as Uint8Array)
    if (!im) continue
    const t = im.find((x) => x.number === 502 && x.wire === 0)?.value
    if (t !== 4) continue
    const f14 = im.find((x) => x.number === 14 && x.wire === 2)
    if (!f14) continue
    const f14m = parseWireMessage(f14.value as Uint8Array)
    const f501 = f14m?.find((x) => x.number === 501 && x.wire === 2)
    if (!f501) continue
    return decodePackedIds(f501.value as Uint8Array)
  }
  return []
}

/** 解码 packed varint 列表 */
function decodePackedIds(data: Uint8Array): number[] {
  const ids: number[] = []
  let off = 0
  while (off < data.length) {
    const r = readVarint(data, off)
    if (!r) break
    ids.push(r.value)
    off = r.next
  }
  return ids
}

/** 从模板 f502[type4].f14.f501 移除一个实例 ID（就地改） */
function removeTemplateInstanceLink(m: WireField[], instanceId: number): boolean {
  for (const f of m) {
    if (f.number !== 502 || f.wire !== 2) continue
    const im = parseWireMessage(f.value as Uint8Array)
    if (!im) continue
    const t = im.find((x) => x.number === 502 && x.wire === 0)?.value
    if (t !== 4) continue
    const f14 = im.find((x) => x.number === 14 && x.wire === 2)
    if (!f14) continue
    const f14m = parseWireMessage(f14.value as Uint8Array)
    if (!f14m) continue
    const f501 = f14m.find((x) => x.number === 501 && x.wire === 2)
    if (!f501) continue
    const ids = decodePackedIds(f501.value as Uint8Array)
    const next = ids.filter((id) => id !== instanceId)
    if (next.length === ids.length) continue
    f501.value = Buffer.concat(next.map((id) => Buffer.from(encodeVarint(id))))
    f14.value = emitWireMessage(f14m)
    f.value = emitWireMessage(im)
    return true
  }
  return false
}

/** 从 root9 num501 注册表移除容器 ID */
function removeFromNum501(section: WireField[], id: number): boolean {
  const num501 = section.find((f) => f.number === 501 && f.wire === 2)
  if (!num501) return false
  const ids = decodePackedIds(num501.value as Uint8Array)
  const next = ids.filter((x) => x !== id)
  if (next.length === ids.length) return false
  num501.value = Buffer.concat(next.map((x) => Buffer.from(encodeVarint(x))))
  return true
}

export interface DeleteUiResult {
  bytes: Uint8Array
  removedIds: number[]
  kind: UiRecordKind
}

const ROOT_CATEGORY_ID = 1073741841

/**
 * 删除一条 root9 502 记录（自动分类并按对应层级维护引用）。
 * 返回新 bytes 和被删除的 ID 集合。
 */
export function deleteUiRecord(bytes: Uint8Array, id: number): DeleteUiResult {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')

  // 定位目标记录
  const targetField = section.find(
    (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === id,
  )
  if (!targetField) throw new Error(`[error] 记录 ${id} 不存在`)

  const targetM = parseWireMessage(targetField.value as Uint8Array)!
  const kind = classifyUiRecord(targetM)
  const removedIds: number[] = []

  // 把 section 的 502 记录收集到数组，方便按 ID 查/删
  const records = section.filter((f) => f.number === 502 && f.wire === 2)

  if (kind === 'official' || kind === 'instance') {
    // 布局控件 / 模板实例：从父容器 f503 移除 + 删记录 + 实例还需从模板 f14 移除
    const parentId = targetM.find((x) => x.number === 504 && x.wire === 0)?.value as number | undefined
    if (parentId !== undefined) {
      const parent = section.find(
        (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === parentId,
      )
      if (parent) {
        const pm = parseWireMessage(parent.value as Uint8Array)!
        removeFromPackedList(pm, 503, id)
        parent.value = emitWireMessage(pm)
      }
    }
    if (kind === 'instance') {
      // 实例 f502[type3].f13 → 模板 ID
      for (const f of targetM) {
        if (f.number !== 502 || f.wire !== 2) continue
        const im = parseWireMessage(f.value as Uint8Array)
        if (!im) continue
        const t = im.find((x) => x.number === 502 && x.wire === 0)?.value
        if (t !== 3) continue
        const f13 = im.find((x) => x.number === 13 && x.wire === 2)
        if (!f13) continue
        const f13m = parseWireMessage(f13.value as Uint8Array)
        const templateId = f13m?.find((x) => x.number === 501 && x.wire === 0)?.value as number
        if (typeof templateId === 'number') {
          const tmplField = section.find(
            (ff) => ff.number === 502 && ff.wire === 2 && recordIdOf(ff.value as Uint8Array) === templateId,
          )
          if (tmplField) {
            const tm = parseWireMessage(tmplField.value as Uint8Array)!
            removeTemplateInstanceLink(tm, id)
            tmplField.value = emitWireMessage(tm)
          }
        }
      }
    }
    removedIds.push(id)
  } else if (kind === 'template') {
    // 控件模板：删所有引用它的实例 + 删模板
    const instanceIds = templateInstanceIds(targetM)
    for (const instId of instanceIds) {
      // 从实例的父容器 f503 移除 + 删实例
      const instField = section.find(
        (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === instId,
      )
      if (instField) {
        const im = parseWireMessage(instField.value as Uint8Array)!
        const parentId = im.find((x) => x.number === 504 && x.wire === 0)?.value as number | undefined
        if (parentId !== undefined) {
          const parent = section.find(
            (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === parentId,
          )
          if (parent) {
            const pm = parseWireMessage(parent.value as Uint8Array)!
            removeFromPackedList(pm, 503, instId)
            parent.value = emitWireMessage(pm)
          }
        }
      }
      removedIds.push(instId)
    }
    removedIds.push(id)
  } else if (kind === 'asset') {
    // 素材：确定顶层容器，删容器 + 组 + 分类副本 + 分类副本组 + num501 + 1841 分类树
    let topId = id
    let copyId = containerPairLink(targetM, 14)
    if (copyId === undefined) {
      // 传入的是分类副本，反查顶层
      const backLink = containerPairLink(targetM, 13)
      if (backLink !== undefined) {
        topId = backLink
        const topField = section.find(
          (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === topId,
        )
        if (topField) {
          copyId = containerPairLink(parseWireMessage(topField.value as Uint8Array)!, 14)
        }
      }
    }
    // 收集要删的组：f504 == topId 或 copyId 的 asset-group
    const groupIds: number[] = []
    for (const f of records) {
      const m = parseWireMessage(f.value as Uint8Array)!
      if (classifyUiRecord(m) !== 'asset-group') continue
      const parentId = m.find((x) => x.number === 504 && x.wire === 0)?.value as number
      if (parentId === topId || parentId === copyId) {
        groupIds.push(recordIdOf(f.value as Uint8Array)!)
      }
    }
    removedIds.push(topId) // 容器
    if (copyId !== undefined) removedIds.push(copyId) // 分类副本
    removedIds.push(...groupIds) // 组
    removeFromNum501(section, topId) // num501 注册表
    // 1841 分类树 f503 移除 copyId
    const rootCat = section.find(
      (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === ROOT_CATEGORY_ID,
    )
    if (rootCat && copyId !== undefined) {
      const rm = parseWireMessage(rootCat.value as Uint8Array)!
      removeFromPackedList(rm, 503, copyId)
      rootCat.value = emitWireMessage(rm)
    }
  } else {
    throw new Error(`[error] 记录 ${id} 是 ${kind}，不支持删除（只能删素材/模板/布局控件）`)
  }

  // 从 section 删除 removedIds 里的 502 记录
  const removeSet = new Set(removedIds)
  const next = section.filter((f) => {
    if (f.number !== 502 || f.wire !== 2) return true
    return !removeSet.has(recordIdOf(f.value as Uint8Array)!)
  })
  section.length = 0
  section.push(...next)
  root9.value = emitWireMessage(section)

  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4),
    }),
    removedIds,
    kind,
  }
}


// ============ 控件模板创建（模板 type4 + 实例 type3，引用素材）============

/** 图片控件「模板」样本（真实编辑器 1073741948，type4，f14=实例列表） */
const BUILTIN_IMAGE_TEMPLATE_RECORD =
  'a81ffc80808004b21f0f5a07a81ffc80808004a81f01b01f05b21f0b6203a81f16a81f02b01f06b21f15720daa1f0afb808080048181808004a81f04b01f04ca1f116209aa1f06e59bbee78987a81f02b01f0fca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820fc80808004ca1fd7035a056200a81f02a81f01b01f0cba1fc6036aad0362a703aa1f63b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f01b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f02b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f03b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00b01f09c01f01a81f02a81f04b01f0cb81f01c21f0a1001180820fc80808004ca1f47fa0100a81f15b01f26ba1f3bfa01221a0ca81fffffffffffffffffff0120ffffffff0f320a1001180820e7808080045200a81f16b01f26b81f01c21f0a1001180820fc80808004'

/** 图片控件「实例」样本（真实编辑器 1073741947，type3，f504=控件组容器） */
const BUILTIN_IMAGE_INSTANCE_RECORD =
  'a81ffb80808004b21f0f5a07a81ffb80808004a81f01b01f05b21f0b6203a81f16a81f02b01f06b21f0f6a07a81ffc80808004a81f03b01f03c01f9080808004ca1f116209aa1f06e59bbee78987a81f02b01f0fca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820fb80808004ca1fd7035a056200a81f02a81f01b01f0cba1fc6036aad0362a703aa1f63b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f01b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f02b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f03b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1ffeff24c4b51ffdff79c3ca1f0cad1f0000a042b51ff4ff9f42d21f0cad1f0000003fb51f0000003fe21f00b01f09c01f01a81f02a81f04b01f0cb81f01c21f0a1001180820fb80808004ca1f47fa0100a81f15b01f26ba1f3bfa01221a0ca81fffffffffffffffffff0120ffffffff0f320a1001180820e7808080045200a81f16b01f26b81f01c21f0a1001180820fb80808004'

/** 模板/实例样本里的 ID 常量 */
const TPL_SELF_ID = 1073741948
const INST_SELF_ID = 1073741947
const TPL_LINK_ID = 1073741948 // 实例里 f13 指向的模板
const INST_CONTAINER_ID = 1073741840 // 实例 f504 控件组容器
const TPL_ASSET_ID = 1073741927 // guide-tap

/** 设置模板 f502[type4].f14.f501 的实例列表 */
function setTemplateInstanceListField(m: WireField[], instanceIds: number[]): void {
  for (const f of m) {
    if (f.number !== 502 || f.wire !== 2) continue
    const im = parseWireMessage(f.value as Uint8Array)
    if (!im) continue
    const t = im.find((x) => x.number === 502 && x.wire === 0)?.value
    if (t !== 4) continue
    const f14 = im.find((x) => x.number === 14 && x.wire === 2)
    if (!f14) continue
    const f14m = parseWireMessage(f14.value as Uint8Array)
    if (!f14m) continue
    const f501 = f14m.find((x) => x.number === 501 && x.wire === 2)
    if (!f501) continue
    f501.value = Buffer.concat(instanceIds.map((id) => Buffer.from(encodeVarint(id))))
    f14.value = emitWireMessage(f14m)
    f.value = emitWireMessage(im)
    return
  }
}

export interface UiTemplateCreateOptions {
  id: number
  name?: string
  /** 素材索引 ID（= 素材库容器 ID） */
  assetId: number
  position?: readonly [number, number]
  size?: readonly [number, number]
}

/**
 * 创建「控件模板」（模板 type4 + 实例 type3 两条记录），引用指定素材。
 * 实例挂在控件组容器 1073741840（不进布局，与布局/素材解耦）。
 * 返回模板 ID、实例 ID 与新 bytes。
 */
export function createUiTemplate(
  bytes: Uint8Array,
  options: UiTemplateCreateOptions
): { bytes: Uint8Array; templateId: number; instanceId: number } {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const instanceId = options.id + 1

  // 模板记录
  let tmpl = Buffer.from(BUILTIN_IMAGE_TEMPLATE_RECORD, 'hex')
  const tmplFields = parseWireMessage(tmpl)
  if (!tmplFields) throw new Error('[error] invalid template record')
  replaceAllVarints(tmplFields, TPL_SELF_ID, options.id)
  replaceAllVarints(tmplFields, TPL_ASSET_ID, options.assetId)
  setTemplateInstanceListField(tmplFields, [instanceId])
  tmpl = Buffer.from(emitWireMessage(tmplFields))

  // 实例记录
  let inst = Buffer.from(BUILTIN_IMAGE_INSTANCE_RECORD, 'hex')
  const instFields = parseWireMessage(inst)
  if (!instFields) throw new Error('[error] invalid instance record')
  replaceAllVarints(instFields, INST_SELF_ID, instanceId)
  replaceAllVarints(instFields, TPL_ASSET_ID, options.assetId)
  replaceAllVarints(instFields, TPL_LINK_ID, options.id)
  inst = Buffer.from(emitWireMessage(instFields))

  // 名字 / 位置 / 尺寸（模板和实例都设，保持一致）
  if (options.name !== undefined) {
    tmpl = Buffer.from(setUiName(tmpl, options.name))
    inst = Buffer.from(setUiName(inst, options.name))
  }
  if (options.position !== undefined || options.size !== undefined) {
    const trans = { position: options.position, size: options.size }
    tmpl = Buffer.from(setUiTransform(tmpl, trans))
    inst = Buffer.from(setUiTransform(inst, trans))
  }

  // 注册进 root9 + 控件组容器 f503
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')
  section.push({ number: 502, wire: 2, value: tmpl })
  section.push({ number: 502, wire: 2, value: inst })
  root9.value = emitWireMessage(section)
  appendToLayoutById(top, INST_CONTAINER_ID, instanceId)

  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4),
    }),
    templateId: options.id,
    instanceId,
  }
}

// ============ 悬浮交互页创建（2026-08-26 轮9 用户修复版规范，4 条记录）============
// 规范样本：ui学习 1073741909（用户编辑器修复后的「主菜单」真初始状态）：
//   模板 + 实例 + 实例侧固有容器素材组 + 关闭按钮（共 4 条）
// 模板 t42 → 地图级共享模板侧固有容器组（首个悬浮交互页创建时一并建立，后续复用）
// ID 布局：实例=base-3, 组=base-2, 关闭按钮=base-1, 模板=base
const FP2_SRC_TEMPLATE = 1073741880
const FP2_SRC_INSTANCE = 1073741883
const FP2_SRC_GROUP = 1073741884
const FP2_SRC_CLOSEBTN = 1073741885
// 首个悬浮页的模板侧组 + 关闭按钮（轮1 样本 1847/1848，仅无共享组时使用）
const FP2_SRC_GROUP_T = 1073741847
const FP2_SRC_CLOSEBTN_T = 1073741848

// 模板 1073741880（638B，t42 在第 2 位）
const BUILTIN_FP_TEMPLATE =
  'a81fb880808004b21f0f5a07a81fb880808004a81f01b01f05b21f0b6203a81f01a81f02b01f06b21f15720daa1f0ab580808004bb80808004a81f04b01f04ca1f14620caa1f09e4b8bbe88f9ce58d95a81f02b01f0fca1f2da20200a81f1ab01f2aba1f21a20208aa1f059780808004a81f1bb01f2ab81f01c21f0a1001180820b880808004ca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820b880808004ca1fc7025a056200a81f02a81f01b01f0cba1fb6026a9d02629702aa1f3fb21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00aa1f42a81f01b21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00aa1f42a81f02b21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00aa1f42a81f03b21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00b01f0ec01f01a81f02a81f04b01f0cb81f01c21f0a1001180820b880808004ca1f258a0200a81f17b01f28ba1f198a0200a81f18b01f28b81f01c21f0a1001180820b880808004ca1f25920200a81f18b01f29ba1f19920200a81f19b01f29b81f01c21f0a1001180820b880808004ca1f2a9a0200a81f19b01f2cba1f1e9a0205b01f919214a81f1ab01f2cb81f01c21f0a1001180820b880808004'
// 实例 1073741883（639B，t42 在第 2 位）
const BUILTIN_FP_INSTANCE =
  'a81fbb80808004b21f0f5a07a81fbb80808004a81f01b01f05b21f0b6203a81f01a81f02b01f06b21f0f6a07a81fb880808004a81f03b01f03c01f9080808004ca1f14620caa1f09e4b8bbe88f9ce58d95a81f02b01f0fca1f2da20200a81f1ab01f2aba1f21a20208aa1f05bc80808004a81f1bb01f2ab81f01c21f0a1001180820bb80808004ca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820bb80808004ca1fc7025a056200a81f02a81f01b01f0cba1fb6026a9d02629702aa1f3fb21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00aa1f42a81f01b21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00aa1f42a81f02b21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00aa1f42a81f03b21f3caa1f0f0d0000803f150000803f1d0000803fb21f00ba1f0cad1f0000803fb51f0000803fc21f00ca1f00d21f0cad1f0000003fb51f0000003fe21f00b01f0ec01f01a81f02a81f04b01f0cb81f01c21f0a1001180820bb80808004ca1f258a0200a81f17b01f28ba1f198a0200a81f18b01f28b81f01c21f0a1001180820bb80808004ca1f25920200a81f18b01f29ba1f19920200a81f19b01f29b81f01c21f0a1001180820bb80808004ca1f2a9a0200a81f19b01f2cba1f1e9a0205b01f919214a81f1ab01f2cb81f01c21f0a1001180820bb80808004'
// 实例侧固有容器素材组 1073741884（164B）
const BUILTIN_FP_GROUP =
  'a81fbc80808004b21f0f5a07a81fbc80808004a81f01b01f05b21f0b6203a81f02a81f02b01f06ba1f05bd80808004ca1f086200a81f02b01f0fca1f2d5a055a00a81f01a81f01b01f0bba1f1d6a055a00a81f01a81f04b01f0bb81f01c21f0a1001180820bc80808004ca1f37aa0200a81f1bb01f2bba1f2baa0212aa1f0ce59bbae69c89e5aeb9e599a8b01f01a81f1cb01f2bb81f01c21f0a1001180820bc80808004'
// 关闭按钮 1073741885（1089B；含 max-uint64，禁止 parse→emit 往返）
const BUILTIN_FP_CLOSEBTN =
  'a81fbd80808004b21f0f5a07a81fbd80808004a81f01b01f05b21f0b6203a81f03a81f02b01f06c01fbc80808004ca1f206218aa1f15e4baa4e4ba92e9a1b5e585b3e997ade68c89e992aea81f02b01f0fca1f09a20300a81f2ab01f3dca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820bd80808004ca1fd7035a056200a81f02a81f01b01f0cba1fc6036aad0362a703aa1f63b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f01b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f02b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f03b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00b01f12c01f01a81f02a81f04b01f0cb81f01c21f0a1001180820bd80808004ca1f5ae20200a81f23b01f34ba1f4ee20235a81f1fb01f01b81fc88d03c01f02da1f0ca81fffffffffffffffffff01e21f06b51f0000d0c1ea1f06b51f0000d0c1f01f3cf81f01a81f24b01f34b81f01c21f0a1001180820bd80808004ca1f31ea0200a81f25b01f36ba1f25ea020ca81f01b01f01c21f00ca1f00a81f26b01f36b81f01c21f0a1001180820bd80808004ca1f40f20100a81f14b01f25ba1f34f2011bc81f01d81f01e21f06b51f00000042f21f06b51f0000d0c1f81f01a81f15b01f25b81f01c21f0a1001180820bd80808004ca1f8102da0200a81f21b01f32ba1ff401da02da01b21f26aa1f12a81f01b01fb78e06b81fbbdab8f90fc01f01b21f09a81f01b01f14ca1f00b81fe9a712ba1fa801aa1f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00b21f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00ba1f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00c21f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00c01fe6f10fa81f22b01f32b81f01c21f0a1001180820bd80808004'

// 模板侧固有容器素材组 1073741847（164B，仅无共享组时用）
const BUILTIN_FP_GROUP_T_HEX =
  'a81f9780808004b21f0f5a07a81f9780808004a81f01b01f05b21f0b6203a81f02a81f02b01f06ba1f059880808004ca1f086200a81f02b01f0fca1f2d5a055a00a81f01a81f01b01f0bba1f1d6a055a00a81f01a81f04b01f0bb81f01c21f0a10011808209780808004ca1f37aa0200a81f1bb01f2bba1f2baa0212aa1f0ce59bbae69c89e5aeb9e599a8b01f01a81f1cb01f2bb81f01c21f0a10011808209780808004'
// 模板侧关闭按钮 1073741848（1089B，仅无共享组时用）
const BUILTIN_FP_CLOSEBTN_T_HEX =
  'a81f9880808004b21f0f5a07a81f9880808004a81f01b01f05b21f0b6203a81f03a81f02b01f06c01f9780808004ca1f206218aa1f15e4baa4e4ba92e9a1b5e585b3e997ade68c89e992aea81f02b01f0fca1f09a20300a81f2ab01f3dca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a10011808209880808004ca1fd7035a056200a81f02a81f01b01f0cba1fc6036aad0362a703aa1f63b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f01b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f02b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f03b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000803fb51f0000803fba1f0cad1f0000803fb51f0000803fc21f0cad1f000070c2b51f000020c2ca1f0cad1f00004042b51f00004042d21f0cad1f0000003fb51f0000003fe21f00b01f12c01f01a81f02a81f04b01f0cb81f01c21f0a10011808209880808004ca1f5ae20200a81f23b01f34ba1f4ee20235a81f1fb01f01b81fc88d03c01f02da1f0ca81fffffffffffffffffff01e21f06b51f0000d0c1ea1f06b51f0000d0c1f01f3cf81f01a81f24b01f34b81f01c21f0a10011808209880808004ca1f31ea0200a81f25b01f36ba1f25ea020ca81f01b01f01c21f00ca1f00a81f26b01f36b81f01c21f0a10011808209880808004ca1f40f20100a81f14b01f25ba1f34f2011bc81f01d81f01e21f06b51f00000042f21f06b51f0000d0c1f81f01a81f15b01f25b81f01c21f0a10011808209880808004ca1f8102da0200a81f21b01f32ba1ff401da02da01b21f26aa1f12a81f01b01fb78e06b81fbbdab8f90fc01f01b21f09a81f01b01f14ca1f00b81fe9a712ba1fa801aa1f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00b21f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00ba1f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00c21f27aa1f00b21f00ba1f0cad1f0000c842b51f0000c842c21f0cad1f0000803fb51f0000803fca1f00c01fe6f10fa81f22b01f32b81f01c21f0a10011808209880808004'


/** 原始字节级 varint 替换（保留 packed 流与 max-uint64，绕开 parse→emit 精度损失） */
function remapVarintBytes(data: Uint8Array, from: number, to: number): Uint8Array {
  const fromBytes = Buffer.from(encodeVarint(from))
  const toBytes = Buffer.from(encodeVarint(to))
  if (fromBytes.length !== toBytes.length) {
    throw new Error('[error] floating-page ID remap requires equal varint width')
  }
  let out = Buffer.from(data)
  let idx = out.indexOf(fromBytes)
  while (idx >= 0) {
    out = Buffer.concat([out.subarray(0, idx), toBytes, out.subarray(idx + fromBytes.length)])
    idx = out.indexOf(fromBytes, idx + toBytes.length)
  }
  return out
}

/** 找地图已有的模板侧固有容器组（任一悬浮交互页模板 t42 引用的组） */
function findSharedFloatingGroup(top: readonly WireField[]): number | undefined {
  for (const rec of root9Records(top)) {
    const m = parseWireMessage(rec.value as Uint8Array)
    if (!m) continue
    const isTemplate = m.some(
      (f) =>
        f.number === 502 &&
        f.wire === 2 &&
        parseWireMessage(f.value as Uint8Array)?.some((x) => x.number === 502 && x.wire === 0 && x.value === 4)
    )
    if (!isTemplate) continue
    for (const f of m) {
      if (f.number !== 505 || f.wire !== 2) continue
      const comp = parseWireMessage(f.value as Uint8Array)
      if (!comp) continue
      if (comp.find((x) => x.number === 502 && x.wire === 0)?.value !== 42) continue
      const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
      const f503m = f503 ? parseWireMessage(f503.value as Uint8Array) : undefined
      const f36 = f503m?.find((x) => x.number === 36 && x.wire === 2)
      const f36m = f36 ? parseWireMessage(f36.value as Uint8Array) : undefined
      const f501 = f36m?.find((x) => x.number === 501 && x.wire === 2)
      if (!f501) continue
      const ids = parsePackedVarints(f501.value as Uint8Array)
      if (ids.length > 0) return ids[0]
    }
  }
  return undefined
}

export type FloatingPageCreateResult = {
  bytes: Uint8Array
  templateId: number
  instanceId: number
  groupTemplateId: number
  groupInstanceId: number
  closeButtonId: number
}

/** 创建悬浮交互页（用户修复版规范：模板+实例+实例侧固有容器组+关闭按钮，共 4 条；无共享组时补模板侧组，共 6 条） */
export function createFloatingPage(
  bytes: Uint8Array,
  options: { id: number; name?: string }
): FloatingPageCreateResult {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const templateId = options.id
  const instanceId = templateId - 3
  const groupId = templateId - 2
  const closeBtnId = templateId - 1
  // 冲突校验：派生 ID 必须全部空闲
  const existing = new Set(root9Records(top).map((f) => recordIdOf(f.value as Uint8Array)))
  const taken = [instanceId, groupId, closeBtnId].filter((id) => existing.has(id))
  if (taken.length > 0) {
    throw new Error(`[error] floating-page 派生 ID 冲突（模板=${templateId}）：${taken.join(',')} 已存在；请换一个 --id`)
  }
  const sharedGroup = findSharedFloatingGroup(top)
  const mk = (hex: string, map: Record<number, number>): Uint8Array => {
    let data = Buffer.from(hex, 'hex')
    for (const [from, to] of Object.entries(map)) {
      data = Buffer.from(remapVarintBytes(data, Number(from), to))
    }
    return data
  }
  // 模板 t42 指向共享模板侧组；无共享组时用轮1样本新建模板侧组+关闭按钮
  let groupTemplateId: number | undefined
  let closeBtnTemplateId: number | undefined
  let tmpl = mk(BUILTIN_FP_TEMPLATE, {
    [FP2_SRC_TEMPLATE]: templateId,
    [FP2_SRC_INSTANCE]: instanceId,
    [FP2_SRC_GROUP_T]: sharedGroup ?? FP2_SRC_GROUP_T
  })
  if (sharedGroup !== undefined) {
    // 模板 t4 悬空回指（源样本含已删实例 1877）→ 通过重映射清除后显式设置
    tmpl = Buffer.from(remapVarintBytes(tmpl, 1073741877, instanceId))
    const tmplFields = parseWireMessage(tmpl)
    if (!tmplFields) throw new Error('[error] invalid floating page template record')
    setTemplateInstanceListField(tmplFields, [instanceId])
    tmpl = Buffer.from(emitWireMessage(tmplFields))
  } else {
    const groupT = mk(BUILTIN_FP_GROUP_T_HEX, { [FP2_SRC_GROUP_T]: templateId + 1 })
    const closeBtnT = mk(BUILTIN_FP_CLOSEBTN_T_HEX, {
      [FP2_SRC_CLOSEBTN_T]: templateId + 2,
      [FP2_SRC_GROUP_T]: templateId + 1
    })
    groupTemplateId = templateId + 1
    closeBtnTemplateId = templateId + 2
    const tmplFields = parseWireMessage(tmpl)
    if (!tmplFields) throw new Error('[error] invalid floating page template record')
    setTemplateInstanceListField(tmplFields, [instanceId])
    tmpl = Buffer.from(emitWireMessage(tmplFields))
    const root9 = top.find((f) => f.number === 9 && f.wire === 2)
    if (!root9) throw new Error('[error] root9 缺失')
    const section = parseWireMessage(root9.value as Uint8Array)
    if (!section) throw new Error('[error] root9 段解析失败')
    section.push({ number: 502, wire: 2, value: groupT })
    section.push({ number: 502, wire: 2, value: closeBtnT })
    root9.value = emitWireMessage(section)
  }
  let inst = mk(BUILTIN_FP_INSTANCE, {
    [FP2_SRC_INSTANCE]: instanceId,
    [FP2_SRC_TEMPLATE]: templateId,
    [FP2_SRC_GROUP]: groupId
  })
  const group = mk(BUILTIN_FP_GROUP, {
    [FP2_SRC_GROUP]: groupId,
    [FP2_SRC_CLOSEBTN]: closeBtnId
  })
  const closeBtn = mk(BUILTIN_FP_CLOSEBTN, {
    [FP2_SRC_CLOSEBTN]: closeBtnId,
    [FP2_SRC_GROUP]: groupId
  })
  if (options.name !== undefined) {
    tmpl = Buffer.from(setUiName(tmpl, options.name))
    inst = Buffer.from(setUiName(inst, options.name))
  }
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')
  section.push({ number: 502, wire: 2, value: tmpl })
  section.push({ number: 502, wire: 2, value: inst })
  section.push({ number: 502, wire: 2, value: group })
  section.push({ number: 502, wire: 2, value: closeBtn })
  root9.value = emitWireMessage(section)
  appendToLayoutById(top, INST_CONTAINER_ID, instanceId)
  const f501 = section.find((f) => f.number === 501 && f.wire === 2)
  if (f501) {
    const ids = parsePackedVarints(f501.value as Uint8Array)
    if (!ids.includes(templateId)) ids.push(templateId)
    if (!ids.includes(groupId)) ids.push(groupId)
    if (groupTemplateId !== undefined && !ids.includes(groupTemplateId)) ids.push(groupTemplateId)
    f501.value = encodePackedVarints(ids)
  }
  root9.value = emitWireMessage(section)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    templateId,
    instanceId,
    groupTemplateId: groupTemplateId ?? (sharedGroup ?? FP2_SRC_GROUP_T),
    groupInstanceId: groupId,
    closeButtonId: closeBtnId
  }
}

// ============ 改素材引用（编辑：模板/控件换素材）============

/** 改记录 f505[f502=38].f503.f31.f6.f4 的素材索引 ID */
function setAssetReference(m: WireField[], assetId: number): boolean {
  for (const f of m) {
    if (f.number !== 505 || f.wire !== 2) continue
    const sub = parseWireMessage(f.value as Uint8Array)
    if (!sub) continue
    const type = sub.find((x) => x.number === 502 && x.wire === 0)?.value
    if (type !== 38) continue
    const f503 = sub.find((x) => x.number === 503 && x.wire === 2)
    if (!f503) continue
    const f503m = parseWireMessage(f503.value as Uint8Array)
    if (!f503m) continue
    const f31 = f503m.find((x) => x.number === 31 && x.wire === 2)
    if (!f31) continue
    const f31m = parseWireMessage(f31.value as Uint8Array)
    if (!f31m) continue
    const f6 = f31m.find((x) => x.number === 6 && x.wire === 2)
    if (!f6) continue
    const f6m = parseWireMessage(f6.value as Uint8Array)
    if (!f6m) continue
    const f4 = f6m.find((x) => x.number === 4 && x.wire === 0)
    if (!f4) continue
    f4.value = assetId
    f6.value = emitWireMessage(f6m)
    f31.value = emitWireMessage(f31m)
    f503.value = emitWireMessage(f503m)
    sub[sub.indexOf(f503)] = f503
    f.value = emitWireMessage(sub)
    return true
  }
  return false
}

/**
 * 改一条控件/模板引用素材的素材索引 ID。
 * 若目标是模板，同时改它所有实例的素材引用（保持一致）。
 */
export function updateUiAssetReference(
  bytes: Uint8Array,
  id: number,
  assetId: number
): { bytes: Uint8Array; changedIds: number[] } {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')

  const targetField = section.find(
    (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === id,
  )
  if (!targetField) throw new Error(`[error] 记录 ${id} 不存在`)
  const targetM = parseWireMessage(targetField.value as Uint8Array)!
  const kind = classifyUiRecord(targetM)

  if (kind !== 'template' && kind !== 'instance' && kind !== 'official') {
    throw new Error(`[error] 记录 ${id} 是 ${kind}，无素材引用可改`)
  }

  const idsToChange: number[] = [id]
  if (kind === 'template') {
    idsToChange.push(...templateInstanceIds(targetM))
  }

  const changedIds: number[] = []
  for (const rid of idsToChange) {
    const recField = section.find(
      (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === rid,
    )
    if (!recField) continue
    const recM = parseWireMessage(recField.value as Uint8Array)!
    if (setAssetReference(recM, assetId)) {
      recField.value = emitWireMessage(recM)
      changedIds.push(rid)
    }
  }
  if (changedIds.length === 0) throw new Error(`[error] 记录 ${id} 无图片源引用可改`)
  root9.value = emitWireMessage(section)

  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4),
    }),
    changedIds,
  }
}


// ============ 素材颜色编辑（改素材容器所有组的图元颜色）============

/** 改组图元颜色 f505.f503.f31.f4 = ARGB int32 */
function setGroupColor(m: WireField[], colorArgb: number): boolean {
  for (const f of m) {
    if (f.number !== 505 || f.wire !== 2) continue
    const sm = parseWireMessage(f.value as Uint8Array)
    if (!sm) continue
    const g503 = sm.find((x) => x.number === 503 && x.wire === 2)
    if (!g503) continue
    const g503m = parseWireMessage(g503.value as Uint8Array)
    if (!g503m) continue
    const g31 = g503m.find((x) => x.number === 31 && x.wire === 2)
    if (!g31) continue
    const g31m = parseWireMessage(g31.value as Uint8Array)
    if (!g31m) continue
    const f4 = g31m.find((x) => x.number === 4 && x.wire === 0)
    if (!f4) continue
    f4.value = colorArgb
    g31.value = emitWireMessage(g31m)
    g503.value = emitWireMessage(g503m)
    f.value = emitWireMessage(sm)
    return true
  }
  return false
}

/**
 * 改一个素材容器（含分类副本）所有图元组的颜色。
 * colorArgb 为 int32 ARGB（0xAARRGGBB，用 cssColorToArgb 转换）。
 */
export function setAssetColor(
  bytes: Uint8Array,
  containerId: number,
  colorArgb: number
): { bytes: Uint8Array; changedIds: number[] } {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')

  // 定位容器 + 分类副本
  const containerField = section.find(
    (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === containerId,
  )
  if (!containerField) throw new Error(`[error] 素材容器 ${containerId} 不存在`)
  const containerM = parseWireMessage(containerField.value as Uint8Array)!
  if (classifyUiRecord(containerM) !== 'asset') {
    throw new Error(`[error] 记录 ${containerId} 不是素材容器`)
  }

  let topId = containerId
  let copyId = containerPairLink(containerM, 14)
  if (copyId === undefined) {
    const backLink = containerPairLink(containerM, 13)
    if (backLink !== undefined) {
      topId = backLink
      const topField = section.find(
        (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === topId,
      )
      if (topField) copyId = containerPairLink(parseWireMessage(topField.value as Uint8Array)!, 14)
    }
  }

  // 改所有组（f504 = topId 或 copyId 的 asset-group）
  const changedIds: number[] = []
  for (const f of section) {
    if (f.number !== 502 || f.wire !== 2) continue
    const m = parseWireMessage(f.value as Uint8Array)
    if (!m) continue
    if (classifyUiRecord(m) !== 'asset-group') continue
    const parentId = m.find((x) => x.number === 504 && x.wire === 0)?.value as number
    if (parentId !== topId && parentId !== copyId) continue
    if (setGroupColor(m, colorArgb)) {
      const gid = recordIdOf(f.value as Uint8Array)!
      f.value = emitWireMessage(m)
      changedIds.push(gid)
    }
  }
  if (changedIds.length === 0) throw new Error(`[error] 素材 ${containerId} 无图元组`)

  root9.value = emitWireMessage(section)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4),
    }),
    changedIds,
  }
}

// ============ 列出：形式变量 / 按钮三状态（2026-08-27 差分闭合）============

export const FORM_VARIABLE_TYPE_NAMES: Record<number, string> = {
  0: '整数',
  1: '浮点数',
  2: '字符串',
  3: '动态文本域'
}

export type FormVariableInfo = {
  name: string
  type: number
  typeName: string
  index: number
}

export type PageVariablesInfo = {
  recordId: number
  pageName: string
  variables: FormVariableInfo[]
}

/**
 * 解析 t41 组件变量列表（t41.f503.f34）：
 * f34 = 重复的 f501 条目；每条 = {f501: 类型码(可缺省), f502: 名字, f503: 序号}
 */
function parseFormVariableList(data: Uint8Array): FormVariableInfo[] {
  const entries: FormVariableInfo[] = []
  let pos = 0
  const readVarint = (): number => {
    let r = 0
    let s = 0
    for (;;) {
      const x = data[pos]
      pos += 1
      r |= (x & 0x7f) << s
      if ((x & 0x80) === 0) break
      s += 7
    }
    return r
  }
  while (pos < data.length) {
    const tag = readVarint()
    const field = tag >> 3
    const wt = tag & 7
    if (wt !== 2) continue
    const len = readVarint()
    const content = data.subarray(pos, pos + len)
    pos += len
    if (field !== 501) continue
    // 条目内容：{f501: 类型, f502: 名字, f503: 序号}
    let type = 0
    let name = ''
    let index = 0
    let p = 0
    const readInner = (): number => {
      let r = 0
      let s = 0
      for (;;) {
        const x = content[p]
        p += 1
        r |= (x & 0x7f) << s
        if ((x & 0x80) === 0) break
        s += 7
      }
      return r
    }
    while (p < content.length) {
      const t2 = readInner()
      const f2 = t2 >> 3
      const w2 = t2 & 7
      if (w2 === 0) {
        let vv = 0
        let s3 = 0
        for (;;) {
          const x = content[p]
          p += 1
          vv |= (x & 0x7f) << s3
          if ((x & 0x80) === 0) break
          s3 += 7
        }
        if (f2 === 501) type = vv
        else if (f2 === 503) index = vv
      } else if (w2 === 2) {
        const ln2 = readInner()
        if (f2 === 502) name = textOf(content.subarray(p, p + ln2))
        p += ln2
      }
    }
    entries.push({ name, type, typeName: FORM_VARIABLE_TYPE_NAMES[type] ?? `未知(${type})`, index })
  }
  return entries
}

/** 取记录的 t41 组件变量列表（无则返回 null） */
function recordFormVariables(m: readonly WireField[]): FormVariableInfo[] | null {
  for (const f of m) {
    if (f.number !== 505 || f.wire !== 2) continue
    const comp = parseWireMessage(f.value as Uint8Array)
    if (!comp) continue
    if (comp.find((x) => x.number === 502 && x.wire === 0)?.value !== 41) continue
    const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
    const f503m = f503 ? parseWireMessage(f503.value as Uint8Array) : undefined
    const f34 = f503m?.find((x) => x.number === 34 && x.wire === 2)
    if (!f34) return null
    const vars = parseFormVariableList(f34.value as Uint8Array)
    return vars.length > 0 ? vars : null
  }
  return null
}

/** 列出地图里所有悬浮交互页（或指定页）的形式变量 */
export function listPageVariables(bytes: Uint8Array, pageId?: number): PageVariablesInfo[] {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseMessageFields(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')
  const out: PageVariablesInfo[] = []
  for (const f of section) {
    if (f.number !== 502 || f.wire !== 2) continue
    const m = parseWireMessage(f.value as Uint8Array)
    if (!m) continue
    const rid = recordIdOf(f.value as Uint8Array)
    if (rid === undefined) continue
    if (pageId !== undefined && rid !== pageId) continue
    // 只处理模板（type4 槽）——实例 t41 与模板双写，避免重复
    const isTemplate = m.some(
      (x) =>
        x.number === 502 &&
        x.wire === 2 &&
        parseWireMessage(x.value as Uint8Array)?.some((y) => y.number === 502 && y.wire === 0 && y.value === 4)
    )
    if (!isTemplate) continue
    const vars = recordFormVariables(m)
    if (vars === null) continue
    const name = recordNameOf(m)
    out.push({ recordId: rid, pageName: name, variables: vars })
  }
  return out
}

/** 按钮三状态：解析 t50 组件 f43.f503 状态块序列 */
export type ButtonStateInfo = {
  index: number
  stateName: string
  materialGroupId: number | null
  hasMaterial: boolean
}

const BUTTON_STATE_NAMES = ['常态', '悬停', '按下', '禁用']
const TAB_STATE_NAMES = ['常态', '悬停', '按下', '选中']

/**
 * 从"状态容器"消息提取状态块（块特征 = 含 f503/f504 子对，字段号 501..504 排序）。
 * 两种布局（2026-08-27 学习资产实读）：
 *   A 打包式（自定义按钮 1853 型）：容器.f503 = 4 块连接
 *   B 展开式（关闭按钮 2021 型）：容器顶层直接 4 块（f502 可能是 config 也可能是块——按块特征过滤）
 */
function extractStateBlocks(container: WireField[] | undefined): Uint8Array[] {
  if (!container) return []
  const isBlock = (m: WireField[] | undefined): boolean =>
    m !== undefined &&
    m.some((x) => x.number === 503 && x.wire === 2) &&
    m.some((x) => x.number === 504 && x.wire === 2)
  // 1) 展开式：顶层直接多个块（字段号 501..504 各一块；config 等字段会被 isBlock 过滤掉）
  const direct = container
    .filter((x) => x.wire === 2 && isBlock(parseWireMessage(x.value as Uint8Array)))
    .map((x) => ({ number: x.number, value: x.value as Uint8Array }))
  if (direct.length >= 2) {
    direct.sort((a, b) => a.number - b.number)
    return direct.map((x) => x.value)
  }
  // 2) 打包式：f503 是块容器（内部多个块）
  const packed = container.find((x) => x.number === 503 && x.wire === 2)
  const packedM = packed ? parseWireMessage(packed.value as Uint8Array) : undefined
  const found: Array<{ number: number; value: Uint8Array }> = []
  if (packedM) {
    for (const st of packedM) {
      if (st.wire !== 2) continue
      const stM = parseWireMessage(st.value as Uint8Array)
      if (isBlock(stM)) found.push({ number: st.number, value: st.value as Uint8Array })
    }
  }
  found.sort((a, b) => a.number - b.number)
  return found.map((x) => x.value)
}

/** 取记录的状态块：按钮 t50 或页签 t58（2026-08-27 学习资产实读双组件支持） */
export function listButtonStates(bytes: Uint8Array, buttonId: number): ButtonStateInfo[] {
  const top = parseMessageFields(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseMessageFields(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')
  const rec = section.find(
    (f) => f.number === 502 && f.wire === 2 && recordIdOf(f.value as Uint8Array) === buttonId
  )
  if (!rec) throw new Error(`[error] 记录 ${buttonId} 不存在`)
  const m = parseWireMessage(rec.value as Uint8Array)
  if (!m) throw new Error('[error] invalid record')
  let blocks: Uint8Array[] = []
  let stateNames = BUTTON_STATE_NAMES
  for (const f of m) {
    if (f.number !== 505 || f.wire !== 2) continue
    const comp = parseWireMessage(f.value as Uint8Array)
    if (!comp) continue
    const compType = comp.find((x) => x.number === 502 && x.wire === 0)?.value
    if (compType === 50) {
      // 按钮 t50：f503.f43 → 状态容器（打包或展开）
      const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
      const f503m = f503 ? parseWireMessage(f503.value as Uint8Array) : undefined
      const f43 = f503m?.find((x) => x.number === 43 && x.wire === 2)
      const f43m = f43 ? parseWireMessage(f43.value as Uint8Array) : undefined
      const found = extractStateBlocks(f43m)
      if (found.length > 0) {
        blocks = found
        stateNames = BUTTON_STATE_NAMES
        break
      }
    } else if (compType === 58) {
      // 页签 t58：f503.f48.f501 = 状态容器
      const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
      const f503m = f503 ? parseWireMessage(f503.value as Uint8Array) : undefined
      const f48 = f503m?.find((x) => x.number === 48 && x.wire === 2)
      const f48m = f48 ? parseWireMessage(f48.value as Uint8Array) : undefined
      const f501 = f48m?.find((x) => x.number === 501 && x.wire === 2)
      const f501m = f501 ? parseWireMessage(f501.value as Uint8Array) : undefined
      const found = extractStateBlocks(f501m)
      if (found.length > 0) {
        blocks = found
        stateNames = TAB_STATE_NAMES
        break
      }
    }
  }
  const out: ButtonStateInfo[] = []
  for (let idx = 0; idx < blocks.length; idx++) {
    const stM = parseWireMessage(blocks[idx])
    if (!stM) continue
    // 素材引用在 block.f501 = {f2:1, f3:8, f4: 素材组ID}（2026-08-27 实读确认，无 f504 层）
    let materialGroupId: number | null = null
    const f501 = stM.find((x) => x.number === 501 && x.wire === 2)
    if (f501) {
      const f501m = parseWireMessage(f501.value as Uint8Array)
      const f4 = f501m?.find((x) => x.number === 4 && x.wire === 0)?.value
      if (typeof f4 === 'number' && f4 !== 0) materialGroupId = f4
    }
    out.push({
      index: idx,
      stateName: stateNames[idx] ?? `状态${idx + 1}`,
      materialGroupId,
      hasMaterial: materialGroupId !== null
    })
  }
  return out
}


// ============ 富版悬浮交互页创建（2026-08-27 学习资产实读，先差分阻塞项再写码）============
// 来源：1073741911「学习资产」底板1-使用(1989) 逐字节提取
// 阻塞项差分结论：
//   - t12 骨架与富版逐字节相同（阻塞项4 消除）
//   - t47 页签项内部 ~180B 含 max-uint64/嵌套 → 整体 2305B hex 提取为 BUILTIN，不构造（阻塞项3）
//   - t44 富版 {f501:1, f502:330002} vs 骨架 {f502:330001}；f503 内部配置字段是 f35（非 f19！）（阻塞项2）
//   - 页签容器/页签/关闭按钮 hex 已提取可 remap（阻塞项1）

// 页签容器 1073742007（184B, 素材组, f503 成员 = [页签1, tips, 关闭按钮, 页签2, 图片]）
const RICH_TAB_CONTAINER =
  'a81fb781808004b21f0f5a07a81fb781808004a81f01b01f05b21f0b6203a81f13a81f02b01f06ba1f19b881808004c481808004c581808004c681808004c781808004ca1f086200a81f02b01f0fca1f2d5a055a00a81f01a81f01b01f0bba1f1d6a055a00a81f01a81f04b01f0bb81f01c21f0a1001180820b781808004ca1f37aa0200a81f1bb01f2bba1f2baa0212aa1f0ce59bbae69c89e5aeb9e599a8b01f01a81f1cb01f2bb81f01c21f0a1001180820b781808004'
// 页签1 1073742008（2305B, 含 t46 基座/t47 6页签项/t48-49 配置/t58 4状态/t37）
const RICH_TAB_1 =
  'a81fb881808004b21f0f5a07a81fb881808004a81f01b01f05b21f0b6203a81f14a81f02b01f06c01fb781808004ca1f116209aa1f06e9a1b5e7adbea81f02b01f0fca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820b881808004ca1fd7035a056200a81f02a81f01b01f0cba1fc6036aad0362a703aa1f63b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1fff3fe2c3b51f29e259c1ca1f0cad1f02004343b51f16a71244d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f01b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1fff3fe2c3b51f29e259c1ca1f0cad1f02004343b51f16a71244d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f02b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1fff3fe2c3b51f29e259c1ca1f0cad1f02004343b51f16a71244d21f0cad1f0000003fb51f0000003fe21f00aa1f66a81f03b21f60aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f0cad1fff3fe2c3b51f29e259c1ca1f0cad1f02004343b51f16a71244d21f0cad1f0000003fb51f0000003fe21f00b01f0fc01f01a81f02a81f04b01f0cb81f01c21f0a1001180820b881808004ca1f5bba0200a81f1db01f2eba1f4fba0236aa1f0cad1f00004843b51f00007042b51f00002042c01f01ca1f0cad1f0000a041b51f0000a041d21f0cad1f0000c041b51f0000c041a81f1eb01f2eb81f01c21f0a1001180820b881808004ca1f9009c20200a81f1eb01f2fba1f8309c202e908aa1fb401aa1f07aa1f0132b01f01b21f43aa1f1ea81f01b21f186a04aa1f0136a81f03b21f0ca81fffffffffffffffffff01b21f0100ba1f1bb21f186a04aa1f0136a81f03b21f0ca81fffffffffffffffffff01ba1f58aa1f07a81fb781808004aa1f0aa81fa681808004b01f01aa1f0aa81fa881808004b01f01aa1f0aa81fab81808004b01f01aa1f0aa81fae81808004b01f01aa1f0aa81fb181808004b01f01aa1f07a81fb481808004b01f01c21f00c81f06d01f01aa1fbe01aa1f11aa1f0be9a1b5e7adbee9a1b95f35b01f01b21f43aa1f1ea81f01b21f186a04aa1f0135a81f03b21f0ca81fffffffffffffffffff01b21f0100ba1f1bb21f186a04aa1f0135a81f03b21f0ca81fffffffffffffffffff01ba1f58aa1f07a81fb781808004aa1f0aa81fa681808004b01f01aa1f0aa81fa881808004b01f01aa1f0aa81fab81808004b01f01aa1f0aa81fae81808004b01f01aa1f07a81fb181808004aa1f0aa81fb481808004b01f01b01f01c21f00c81f05d01f01aa1fb401aa1f11aa1f0be9a1b5e7adbee9a1b95f34b01f01b21f43aa1f1ea81f01b21f186a04aa1f0134a81f03b21f0ca81fffffffffffffffffff01b21f0100ba1f1bb21f186a04aa1f0134a81f03b21f0ca81fffffffffffffffffff01ba1f4eaa1f0aa81fa681808004b01f01aa1f0aa81fa881808004b01f01aa1f0aa81fab81808004b01f01aa1f07a81fae81808004aa1f0aa81fb181808004b01f01aa1f0aa81fb481808004b01f01b01f01c21f00c81f04d01f01aa1fb401aa1f11aa1f0be9a1b5e7adbee9a1b95f33b01f01b21f43aa1f1ea81f01b21f186a04aa1f0133a81f03b21f0ca81fffffffffffffffffff01b21f0100ba1f1bb21f186a04aa1f0133a81f03b21f0ca81fffffffffffffffffff01ba1f4eaa1f0aa81fa681808004b01f01aa1f0aa81fa881808004b01f01aa1f07a81fab81808004aa1f0aa81fae81808004b01f01aa1f0aa81fb181808004b01f01aa1f0aa81fb481808004b01f01b01f01c21f00c81f03d01f01aa1fb401aa1f11aa1f0be9a1b5e7adbee9a1b95f32b01f01b21f43aa1f1ea81f01b21f186a04aa1f0132a81f03b21f0ca81fffffffffffffffffff01b21f0100ba1f1bb21f186a04aa1f0132a81f03b21f0ca81fffffffffffffffffff01ba1f4eaa1f0aa81fa681808004b01f01aa1f07a81fa881808004aa1f0aa81fab81808004b01f01aa1f0aa81fae81808004b01f01aa1f0aa81fb181808004b01f01aa1f0aa81fb481808004b01f01b01f01c21f00c81f02d01f01aa1fc001aa1f11aa1f0be9a1b5e7adbee9a1b95f31b01f01b21f45aa1f1ea81f01b21f186a04aa1f0131a81f03b21f0ca81fffffffffffffffffff01b21f03eb8e06ba1f1bb21f186a04aa1f0131a81f03b21f0ca81fffffffffffffffffff01ba1f58aa1f07a81fb781808004aa1f07a81fa681808004aa1f0aa81fa881808004b01f01aa1f0aa81fab81808004b01f01aa1f0aa81fae81808004b01f01aa1f0aa81fb181808004b01f01aa1f0aa81fb481808004b01f01b01f01c21f00c81f01d01f01b01f06a81f1fb01f2fb81f01c21f0a1001180820b881808004ca1f3cca0200a81f1fb01f30ba1f30ca0217a81f01b21f00ba1f00c01f01ca1f00d21f00d81fdb8d03a81f20b01f30b81f01c21f0a1001180820b881808004ca1f30d20200a81f20b01f31ba1f24d2020ba81f01b01f01b81f86c413a81f21b01f31b81f01c21f0a1001180820b881808004ca1f8902fa0200a81f28b01f3aba1ffc018203e201aa1fde01aa1f31aa1f0a1001180820b981808004b21f00ba1f0cad1f00004843b51f00007042c21f0cad1f0000803fb51f0000803fca1f00b21f31aa1f0a1001180820bb81808004b21f00ba1f0cad1f00004843b51f00007042c21f0cad1f0000803fb51f0000803fca1f00ba1f31aa1f0a1001180820be81808004b21f00ba1f0cad1f00004843b51f00007042c21f0cad1f0000803fb51f0000803fca1f00c21f31aa1f0a1001180820c181808004b21f00ba1f0cad1f00004843b51f00007042c21f0cad1f0000803fb51f0000803fca1f00c81f01d21f08e6a0b7e5bc8f5f31a81f2ab01f3ab81f01c21f0a1001180820b881808004ca1f40f20100a81f14b01f25ba1f34f2011bc81f01d81f01e21f06b51f00001042f21f06b51f0000d0c1f81f01a81f15b01f25b81f01c21f0a1001180820b881808004'
// 内容页素材组 1073741990（153B, 空组, f503 成员 = [1991]→remap 到自身避免悬空）
const RICH_PAGE_GROUP =
  'a81fa681808004b21f0f5a07a81fa681808004a81f01b01f05b21f0b6203a81f02a81f02b01f06ba1f05a781808004ca1f086200a81f02b01f0fca1f2d5a055a00a81f01a81f01b01f0bba1f1d6a055a00a81f01a81f04b01f0bb81f01c21f0a1001180820a681808004ca1f2caa0200a81f1bb01f2bba1f20aa0207aa1f0131b01f01a81f1cb01f2bb81f01c21f0a1001180820a681808004'
// 状态素材组（默认 2009 / 悬浮 2011 / 按下 2014 / 选中 2017，646-651B）
const RICH_STATE_DEFAULT =
  'a81fb981808004b21f0f5a07a81fb981808004a81f01b01f05b21f2d8201055a00a81f01a81f06b01f37ba1f1cf20203a81f01a81f27b01f37b81f01c21f0a1001180820b981808004ba1f05ba81808004ca1f206218aa1f15e9bb98e8aea4e78ab6e68081e7b4a0e69d90e7bb84a81f02b01f0fca1fa4035a056200a81f02a81f01b01f0cba1f93036afa0262f402aa1f57b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f01b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f02b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f03b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00c01f01a81f02a81f04b01f0cb81f01c21f0a1001180820b981808004ca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820b981808004ca1f37f20200a81f26b01f38ba1f2bfa02120a00120cad1f00004842b51f000048421802a81f28b01f38b81f01c21f0a1001180820b981808004'
const RICH_STATE_HOVER =
  'a81fbb81808004b21f0f5a07a81fbb81808004a81f01b01f05b21f2d8201055a00a81f01a81f06b01f37ba1f1cf20203a81f01a81f27b01f37b81f01c21f0a1001180820bb81808004ba1f0abc81808004bd81808004ca1f206218aa1f15e682ace6b5aee78ab6e68081e7b4a0e69d90e7bb84a81f02b01f0fca1fa4035a056200a81f02a81f01b01f0cba1f93036afa0262f402aa1f57b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f01b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f02b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f03b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00c01f01a81f02a81f04b01f0cb81f01c21f0a1001180820bb81808004ca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820bb81808004ca1f37f20200a81f26b01f38ba1f2bfa02120a00120cad1f00004842b51f000048421802a81f28b01f38b81f01c21f0a1001180820bb81808004'
const RICH_STATE_PRESSED =
  'a81fbe81808004b21f0f5a07a81fbe81808004a81f01b01f05b21f2d8201055a00a81f01a81f06b01f37ba1f1cf20203a81f01a81f27b01f37b81f01c21f0a1001180820be81808004ba1f0abf81808004c081808004ca1f206218aa1f15e68c89e4b88be78ab6e68081e7b4a0e69d90e7bb84a81f02b01f0fca1fa4035a056200a81f02a81f01b01f0cba1f93036afa0262f402aa1f57b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f01b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f02b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f03b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00c01f01a81f02a81f04b01f0cb81f01c21f0a1001180820be81808004ca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820be81808004ca1f37f20200a81f26b01f38ba1f2bfa02120a00120cad1f00004842b51f000048421802a81f28b01f38b81f01c21f0a1001180820be81808004'
const RICH_STATE_SELECTED =
  'a81fc181808004b21f0f5a07a81fc181808004a81f01b01f05b21f2d8201055a00a81f01a81f06b01f37ba1f1cf20203a81f01a81f27b01f37b81f01c21f0a1001180820c181808004ba1f0ac281808004c381808004ca1f206218aa1f15e98089e4b8ade78ab6e68081e7b4a0e69d90e7bb84a81f02b01f0fca1fa4035a056200a81f02a81f01b01f0cba1f93036afa0262f402aa1f57b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f01b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f02b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00aa1f5aa81f03b21f54aa1f0f0d0000803f150000803f1d0000803fb21f0cad1f0000003fb51f0000003fba1f0cad1f0000003fb51f0000003fc21f00ca1f0cad1f00004843b51f00007042d21f0cad1f0000003fb51f0000003fe21f00c01f01a81f02a81f04b01f0cb81f01c21f0a1001180820c181808004ca1f2d72057a00a81f05a81f04b01f17ba1f1d72057a00a81f05a81f05b01f17b81f01c21f0a1001180820c181808004ca1f37f20200a81f26b01f38ba1f2bfa02120a00120cad1f00004842b51f000048421802a81f28b01f38b81f01c21f0a1001180820c181808004'

/** 富版悬浮交互页选项 */
export type RichFloatingPageOptions = {
  id: number
  name?: string
  variables?: Array<{ name: string; type: number }>
}

/** 富版悬浮交互页创建结果 */
export type RichFloatingPageCreateResult = FloatingPageCreateResult & {
  pageGroupIds: number[]
  tabContainerId: number
  tabId: number
  stateGroupIds: [number, number, number, number]
}

/**
 * 创建富版悬浮交互页（6 内容组 + 页签（6页签项+4状态）+ 4 状态素材组）
 * 来源：1073741911 底板1-使用 逐字节实读，2026-08-27 阻塞项差分完成后实现
 * ID 派生：模板=id, 实例=id-3, 组=id-2, 关闭按钮=id-1, 内容组1-6=id-4..id-9,
 * 页签容器=id-10, 页签1=id-11, 状态组默认/悬浮/按下/选中=id-12..id-15
 */
export function createFloatingPageRich(
  bytes: Uint8Array,
  options: RichFloatingPageOptions
): RichFloatingPageCreateResult {
  const top = parseWireMessage(bytes.slice(20, -4))
  if (!top) throw new Error('[error] malformed GIL payload')
  const T = options.id
  const instanceId = T - 3
  const groupId = T - 2
  const closeBtnId = T - 1
  const pageGroupIds = [T - 4, T - 5, T - 6, T - 7, T - 8, T - 9]
  const tabContainerId = T - 10
  const tabId = T - 11
  const stateGroupIds: [number, number, number, number] = [T - 12, T - 13, T - 14, T - 15]
  const allIds = [instanceId, groupId, closeBtnId, ...pageGroupIds, tabContainerId, tabId, ...stateGroupIds]
  const existing = new Set(root9Records(top).map((f) => recordIdOf(f.value as Uint8Array)))
  const taken = allIds.filter((id) => existing.has(id))
  if (taken.length > 0) {
    throw new Error(`[error] 富版派生 ID 冲突: ${taken.join(',')} 已存在；请换一个 --id`)
  }
  const mk = (hex: string, map: Record<number, number>): Uint8Array => {
    let data = Buffer.from(hex, 'hex')
    for (const [from, to] of Object.entries(map)) data = Buffer.from(remapVarintBytes(data, Number(from), to))
    return data
  }
  // 1) 骨架模板
  let tmpl = mk(BUILTIN_FP_TEMPLATE, {
    [FP2_SRC_TEMPLATE]: T,
    [FP2_SRC_INSTANCE]: instanceId,
    [FP2_SRC_GROUP_T]: FP2_SRC_GROUP_T
  })
  // 2) 模板改造：t42 追加内容组 ID + 页签容器 ID
  const tmplFields = parseWireMessage(tmpl)
  if (!tmplFields) throw new Error('[error] invalid floating page template')
  for (const f of tmplFields) {
    if (f.number !== 505 || f.wire !== 2) continue
    const comp = parseWireMessage(f.value as Uint8Array)
    if (comp?.find((x) => x.number === 502 && x.wire === 0)?.value !== 42) continue
    const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
    const f503m = f503 ? parseWireMessage(f503.value as Uint8Array) : undefined
    const f36 = f503m?.find((x) => x.number === 36 && x.wire === 2)
    const f36m = f36 ? parseWireMessage(f36.value as Uint8Array) : undefined
    const f501 = f36m?.find((x) => x.number === 501 && x.wire === 2)
    if (f501) {
      const ids = parsePackedVarints(f501.value as Uint8Array)
      for (const nid of [...pageGroupIds, tabContainerId]) if (!ids.includes(nid)) ids.push(nid)
      f501.value = encodePackedVarints(ids)
      f36!.value = emitWireMessage(f36m!)
      f503!.value = emitWireMessage(f503m!)
      f.value = emitWireMessage(comp)
    }
  }
  // 3) t41 形式变量（追加选项；f503 序号在条目 f501 内部）
  if (options.variables && options.variables.length > 0) {
    for (const f of tmplFields) {
      if (f.number !== 505 || f.wire !== 2) continue
      const comp = parseWireMessage(f.value as Uint8Array)
      if (comp?.find((x) => x.number === 502 && x.wire === 0)?.value !== 41) continue
      const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
      const f503m = f503 ? parseWireMessage(f503.value as Uint8Array) : undefined
      const f34 = f503m?.find((x) => x.number === 34 && x.wire === 2)
      if (f34) {
        const entryFields: WireField[] = parseWireMessage(f34.value as Uint8Array) ?? []
        let seq = 1
        for (const st of entryFields) {
          if (st.number === 501 && st.wire === 2) {
            const stM = parseWireMessage(st.value as Uint8Array)
            const idx = stM?.find((x) => x.number === 503 && x.wire === 0)?.value
            if (typeof idx === 'number' && idx >= seq) seq = idx + 1
          }
        }
        for (const v of options.variables) {
          const nameBytes = Buffer.from(v.name, 'utf-8')
          const inner: WireField[] = [
            { number: 501, wire: 0, value: v.type },
            { number: 502, wire: 2, value: nameBytes },
            { number: 503, wire: 0, value: seq }
          ]
          entryFields.push({ number: 501, wire: 2, value: emitWireMessage(inner) })
          seq++
        }
        f34.value = emitWireMessage(entryFields)
        f503!.value = emitWireMessage(f503m!)
        f.value = emitWireMessage(comp)
      }
    }
  }
  // 4) t44 改为富版标记 {f501:1, f502:330002}（组件级 parse→emit）
  // 注意：f503 内部配置字段是 f35（不是 f19！）——`9a02` 标签编码 field 35
  // 骨架 f35 = {f502: 330001}；富版 = {f501: 1, f502: 330002}
  for (const f of tmplFields) {
    if (f.number !== 505 || f.wire !== 2) continue
    const comp = parseWireMessage(f.value as Uint8Array)
    if (comp?.find((x) => x.number === 502 && x.wire === 0)?.value !== 44) continue
    const f503 = comp.find((x) => x.number === 503 && x.wire === 2)
    const f503m = f503 ? parseWireMessage(f503.value as Uint8Array) : undefined
    const f35 = f503m?.find((x) => x.number === 35 && x.wire === 2)
    if (f35) {
      const newF35: WireField[] = [
        { number: 501, wire: 0, value: 1 },
        { number: 502, wire: 0, value: 330002 }
      ]
      f35.value = emitWireMessage(newF35)
      f503!.value = emitWireMessage(f503m!)
      f.value = emitWireMessage(comp)
    }
  }
  // 5) 清除模板 t4 悬空回指 + 设置名字
  tmpl = Buffer.from(remapVarintBytes(Buffer.from(emitWireMessage(tmplFields)), 1073741877, instanceId))
  const tFields = parseWireMessage(tmpl)
  if (!tFields) throw new Error('[error] invalid template after t4 set')
  setTemplateInstanceListField(tFields, [instanceId])
  tmpl = Buffer.from(emitWireMessage(tFields))
  if (options.name !== undefined) tmpl = Buffer.from(setUiName(tmpl, options.name))
  // 6) 创建骨架实例/组/关闭按钮
  let inst = mk(BUILTIN_FP_INSTANCE, {
    [FP2_SRC_INSTANCE]: instanceId,
    [FP2_SRC_TEMPLATE]: T,
    [FP2_SRC_GROUP]: groupId
  })
  const group = mk(BUILTIN_FP_GROUP, { [FP2_SRC_GROUP]: groupId, [FP2_SRC_CLOSEBTN]: closeBtnId })
  const closeBtn = mk(BUILTIN_FP_CLOSEBTN, { [FP2_SRC_CLOSEBTN]: closeBtnId, [FP2_SRC_GROUP]: groupId })
  if (options.name !== undefined) inst = Buffer.from(setUiName(inst, options.name))
  // 7) 6 个内容页素材组（f503 成员置空——学习资产子记录引用了本图不存在的素材 1884，补子记录反而悬空）
  const pageGroups = pageGroupIds.map((gid) => {
    const pg = mk(RICH_PAGE_GROUP, { [1073741990]: gid })
    const pgFields = parseWireMessage(pg)
    if (pgFields) {
      const f503 = pgFields.find((x) => x.number === 503 && x.wire === 2)
      if (f503) f503.value = encodePackedVarints([])
      return Buffer.from(emitWireMessage(pgFields))
    }
    return pg
  })
  // 8) 页签容器（成员改为 [tabId]，去掉 tips/关闭按钮/页签2/图片 占位）
  const tabContainer = mk(RICH_TAB_CONTAINER, {
    [1073742007]: tabContainerId,
    [1073742008]: tabId,
    [1073742020]: tabContainerId,
    [1073742021]: tabContainerId,
    [1073742022]: tabContainerId,
    [1073742023]: tabContainerId
  })
  const tcFields = parseWireMessage(tabContainer)
  if (!tcFields) throw new Error('[error] invalid tab container')
  const tcF503 = tcFields.find((x) => x.number === 503 && x.wire === 2)
  if (tcF503) tcF503.value = encodePackedVarints([tabId])
  // 9) 页签1（2305B，含 t47 6页签项 + t58 4状态）
  const tab1 = mk(RICH_TAB_1, {
    [1073742008]: tabId,
    [1073742007]: tabContainerId,
    [1073741990]: pageGroupIds[0],
    [1073741992]: pageGroupIds[1],
    [1073741995]: pageGroupIds[2],
    [1073741998]: pageGroupIds[3],
    [1073742001]: pageGroupIds[4],
    [1073742004]: pageGroupIds[5],
    [1073742009]: stateGroupIds[0],
    [1073742011]: stateGroupIds[1],
    [1073742014]: stateGroupIds[2],
    [1073742017]: stateGroupIds[3]
  })
  // 10) 4 状态素材组（f503 成员置空——子记录 2010/2012 等未创建，避免悬空）
  const stateGroups = [
    mk(RICH_STATE_DEFAULT, { [1073742009]: stateGroupIds[0] }),
    mk(RICH_STATE_HOVER, { [1073742011]: stateGroupIds[1] }),
    mk(RICH_STATE_PRESSED, { [1073742014]: stateGroupIds[2] }),
    mk(RICH_STATE_SELECTED, { [1073742017]: stateGroupIds[3] })
  ].map((sg) => {
    const sgFields = parseWireMessage(sg)
    if (sgFields) {
      const f503 = sgFields.find((x) => x.number === 503 && x.wire === 2)
      if (f503) f503.value = encodePackedVarints([])
      return Buffer.from(emitWireMessage(sgFields))
    }
    return sg
  })
  // 11) 全部推入 root9
  const root9 = top.find((f) => f.number === 9 && f.wire === 2)
  if (!root9) throw new Error('[error] root9 缺失')
  const section = parseWireMessage(root9.value as Uint8Array)
  if (!section) throw new Error('[error] root9 段解析失败')
  section.push({ number: 502, wire: 2, value: tmpl })
  section.push({ number: 502, wire: 2, value: inst })
  section.push({ number: 502, wire: 2, value: group })
  section.push({ number: 502, wire: 2, value: closeBtn })
  for (const pg of pageGroups) section.push({ number: 502, wire: 2, value: pg })
  section.push({ number: 502, wire: 2, value: Buffer.from(tcFields ? emitWireMessage(tcFields) : tabContainer) })
  section.push({ number: 502, wire: 2, value: tab1 })
  for (const sg of stateGroups) section.push({ number: 502, wire: 2, value: sg })
  // 12) 注册容器 + f501
  appendToLayoutById(top, INST_CONTAINER_ID, instanceId)
  const f501 = section.find((f) => f.number === 501 && f.wire === 2)
  if (f501) {
    const ids = parsePackedVarints(f501.value as Uint8Array)
    for (const nid of [T, groupId, ...pageGroupIds, tabContainerId, tabId, ...stateGroupIds]) {
      if (!ids.includes(nid)) ids.push(nid)
    }
    f501.value = encodePackedVarints(ids)
  }
  root9.value = emitWireMessage(section)
  return {
    bytes: buildFile(emitWireMessage(top), {
      schema: readUint32BE(bytes, 4),
      headTag: readUint32BE(bytes, 8),
      fileType: readUint32BE(bytes, 12),
      tailTag: readUint32BE(bytes, bytes.length - 4)
    }),
    templateId: T,
    instanceId,
    groupTemplateId: FP2_SRC_GROUP_T,
    groupInstanceId: groupId,
    closeButtonId: closeBtnId,
    pageGroupIds,
    tabContainerId,
    tabId,
    stateGroupIds
  }
}
