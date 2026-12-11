import { type WireField } from './static_assembly/wire.js'

/**
 * root25 外围系统容器（计分组 f2 / 成就 f3 / 排行榜 f4）的**裸解码骨架**。
 *
 * 现状（2026-12-10，只读扫盘）：本地真实存档 15 张地图 + `.gsts/backups` 9042 份历史备份 +
 * 宿主仓库 444 个 `.gil` 样本里，`root25.f2` 恒为 58B、`root25.f4` 恒为 23B 的编辑器默认壳
 * （只有 f3 成就组随编辑变化）。也就是说「计分组四档分数 / 排行榜显示优先级·格式·重置·排序」
 * 这些字段**没有非默认样本可以对号**，按官方文档顺序猜字段号是禁止的。
 *
 * 因此本模块只输出**结构 + 原值**（字段号 / wire / uint64 / int64 / 文本 / 嵌套 / 原始 hex），
 * 供证据抓取与后续写入时的「未知字段原样保留」使用；在拿到非默认样本前不提供 spec 形状，
 * 也不做任何写入。成就组 f3 的语义读写已在 `gil_achievements.ts` 实现。
 *
 * 注意：共享的 `wire.ts parseWireMessage` 用 32 位 JS 位运算解 varint，超过 2^32 的值会被截断
 * （实测默认计分组 f5 的 2^64-20 被读成 -4），所以这里自带 BigInt 精确解码器。
 */

export const OUTER_SYSTEM_ROOT = 25
export const SCORING_SECTION_FIELD = 2
export const ACHIEVEMENT_SECTION_FIELD = 3
export const LEADERBOARD_SECTION_FIELD = 4

/** uint64 超出 Number.MAX_SAFE_INTEGER 时以十进制字符串返回，避免 JSON / 打印丢精度。 */
export type RawWireNumber = number | string

export type RawFieldView = {
  number: number
  wire: number
  /** wire=0：无符号 varint 原值。 */
  uint64?: RawWireNumber
  /** wire=0 且 > 2^63-1：按 int64 二补码解释的值（计分组分数是负数）。 */
  int64?: RawWireNumber
  /** wire=2：字节长度。 */
  length?: number
  /** wire=2：可解码为可打印 UTF-8 时的文本。 */
  text?: string
  /** wire=2：不可当文本/消息解释时的原始字节（最多 32B）。 */
  hex?: string
  /** wire=2 且字节本身是一个可解的消息：一层嵌套字段。 */
  message?: RawFieldView[]
}

export type RawSectionView = {
  field: number
  label: string
  present: boolean
  bytes: number
  fields: RawFieldView[]
}

export type Root25RawView = {
  /** 地图是否带 root25 容器（所有已保存地图都有，默认壳 131B）。 */
  present: boolean
  bytes: number
  sections: RawSectionView[]
  /** f2/f3/f4 之外的 root25 字段（未来编辑器扩展），原样返回供写回保留。 */
  unknownFields: RawFieldView[]
}

type ExactField = {
  number: number
  wire: number
  /** wire=0 的无符号值。 */
  uint?: bigint
  /** wire=1/2/5 的字节。 */
  bytes?: Uint8Array
}

const SECTION_LABELS: Record<number, string> = {
  [SCORING_SECTION_FIELD]: '计分组',
  [ACHIEVEMENT_SECTION_FIELD]: '成就',
  [LEADERBOARD_SECTION_FIELD]: '排行榜'
}

const MAX_NESTING = 3
const HEX_PREVIEW = 32
const INT64_SIGN = 1n << 63n
const UINT64_SPAN = 1n << 64n

function readVarintExact(
  data: Uint8Array,
  offset: number
): { value: bigint; next: number } | undefined {
  let value = 0n
  let shift = 0n
  let cur = offset
  while (cur < data.length && shift < 64n) {
    const byte = data[cur++]
    value |= BigInt(byte & 0x7f) << shift
    if ((byte & 0x80) === 0) return { value, next: cur }
    shift += 7n
  }
  return undefined
}

/** 精确 protobuf 风格解码；结构非法返回 undefined（与 wire.ts 同语义，但没有 32 位截断）。 */
function parseExact(data: Uint8Array): ExactField[] | undefined {
  const fields: ExactField[] = []
  let offset = 0
  while (offset < data.length) {
    const key = readVarintExact(data, offset)
    if (!key) return undefined
    offset = key.next
    const number = Number(key.value >> 3n)
    const wire = Number(key.value & 7n)
    if (number === 0) return undefined
    if (wire === 0) {
      const value = readVarintExact(data, offset)
      if (!value) return undefined
      fields.push({ number, wire, uint: value.value })
      offset = value.next
    } else if (wire === 1) {
      if (offset + 8 > data.length) return undefined
      fields.push({ number, wire, bytes: data.subarray(offset, offset + 8) })
      offset += 8
    } else if (wire === 5) {
      if (offset + 4 > data.length) return undefined
      fields.push({ number, wire, bytes: data.subarray(offset, offset + 4) })
      offset += 4
    } else if (wire === 2) {
      const length = readVarintExact(data, offset)
      if (!length) return undefined
      const start = length.next
      const end = start + Number(length.value)
      if (end > data.length) return undefined
      fields.push({ number, wire, bytes: data.subarray(start, end) })
      offset = end
    } else {
      return undefined
    }
  }
  return fields
}

function numberOf(value: bigint): RawWireNumber {
  if (value <= BigInt(Number.MAX_SAFE_INTEGER)) return Number(value)
  return value.toString()
}

function printableText(bytes: Uint8Array): string | undefined {
  if (bytes.length === 0) return undefined
  let text: string
  try {
    text = new TextDecoder('utf-8', { fatal: true }).decode(bytes)
  } catch {
    return undefined
  }
  let printable = 0
  for (const ch of text) {
    const code = ch.codePointAt(0) ?? 0
    if (code >= 32 || code === 9 || code === 10 || code === 13) printable++
  }
  return printable / text.length >= 0.9 ? text : undefined
}

function hexOf(bytes: Uint8Array): string {
  return Buffer.from(bytes.subarray(0, HEX_PREVIEW)).toString('hex')
}

function nested(bytes: Uint8Array, depth: number): RawFieldView[] | undefined {
  if (depth >= MAX_NESTING) return undefined
  const inner = parseExact(bytes)
  if (!inner || inner.length === 0) return undefined
  return viewOf(inner, depth + 1)
}

function viewOf(fields: readonly ExactField[], depth: number): RawFieldView[] {
  return fields.map((field) => {
    if (field.wire === 0) {
      const value = field.uint as bigint
      const view: RawFieldView = { number: field.number, wire: 0, uint64: numberOf(value) }
      if (value >= INT64_SIGN) view.int64 = numberOf(value - UINT64_SPAN)
      return view
    }
    const bytes = field.bytes as Uint8Array
    const view: RawFieldView = { number: field.number, wire: field.wire, length: bytes.length }
    if (field.wire !== 2) {
      view.hex = hexOf(bytes)
      return view
    }
    const text = printableText(bytes)
    if (text !== undefined) {
      view.text = text
      return view
    }
    const message = nested(bytes, depth)
    if (message) {
      view.message = message
      return view
    }
    view.hex = hexOf(bytes)
    return view
  })
}

function payloadOf(bytes: Uint8Array): Uint8Array {
  return bytes.slice(20, -4)
}

function sectionView(field: number, sectionBytes: Uint8Array | undefined): RawSectionView {
  const label = SECTION_LABELS[field]
  if (!sectionBytes) return { field, label, present: false, bytes: 0, fields: [] }
  return {
    field,
    label,
    present: true,
    bytes: sectionBytes.length,
    fields: viewOf(parseExact(sectionBytes) ?? [], 0)
  }
}

/** 读 root25 裸结构；root25 缺失返回 present=false（不抛错：未保存过外围系统的地图是合法状态）。 */
export function readRoot25Raw(bytes: Uint8Array): Root25RawView {
  const top = parseExact(payloadOf(bytes))
  const root = top?.find((f) => f.number === OUTER_SYSTEM_ROOT && f.wire === 2)
  if (!root || !root.bytes) {
    return {
      present: false,
      bytes: 0,
      sections: [SCORING_SECTION_FIELD, ACHIEVEMENT_SECTION_FIELD, LEADERBOARD_SECTION_FIELD].map(
        (field) => sectionView(field, undefined)
      ),
      unknownFields: []
    }
  }
  const rootBytes = root.bytes
  const rootFields = parseExact(rootBytes) ?? []
  const sections = [SCORING_SECTION_FIELD, ACHIEVEMENT_SECTION_FIELD, LEADERBOARD_SECTION_FIELD].map(
    (field) => sectionView(field, rootFields.find((f) => f.number === field && f.wire === 2)?.bytes)
  )
  const known = new Set([SCORING_SECTION_FIELD, ACHIEVEMENT_SECTION_FIELD, LEADERBOARD_SECTION_FIELD])
  return {
    present: true,
    bytes: rootBytes.length,
    sections,
    unknownFields: viewOf(
      rootFields.filter((f) => !known.has(f.number)),
      0
    )
  }
}

// ─────────────── 礼盒 / 关卡结算：无样本，fail-closed ───────────────

export type UnprovenOuterSystemId = 'giftboxes' | 'settlement'

/** 明确 not-supported 错误码（CLI 退出码 1；--format json 时 stdout 给结构化信封）。 */
export const UNPROVEN_OUTER_CODE: Record<UnprovenOuterSystemId, string> = {
  giftboxes: 'E_GIFTBOX_WIRE_UNPROVEN',
  settlement: 'E_SETTLEMENT_WIRE_UNPROVEN'
}

export type UnprovenOuterSystemReport = {
  schemaVersion: 1
  kind: 'outer-system-not-supported'
  supported: false
  system: UnprovenOuterSystemId
  code: string
  reason: string
  evidence: string[]
  nextStep: string
}

/**
 * 奇域礼盒 / 关卡结算设置的 wire 缺口报告。
 *
 * 2026-12-10 只读扫盘结论（见 EVIDENCE.json）：
 *   - 礼盒：真实存档 15 张地图 + .gsts/backups 9042 份历史备份 + 宿主仓库 444 个 .gil 里，
 *     UTF-8「礼盒」0 命中；礼盒条目带「描述内容」自由文本，若配置过至少应在某个 root 里留下文本。
 *     ⇒ 礼盒数据很可能不在 .gil（云端/独立存档），没有 wire 可写。
 *   - 关卡结算设置：只有枚举（阵营/个人结算、排名比较顺序）+ 布尔（启用游戏内排名），无文本，
 *     10,000+ 份快照之间无法用 root 级 diff 定位；需要用户先在编辑器里改一次「结算」页签再差分。
 * 两条都禁止按官方文档顺序猜 root/字段号。
 */
export function unprovenOuterSystemReport(
  system: UnprovenOuterSystemId
): UnprovenOuterSystemReport {
  const reason =
    system === 'giftboxes'
      ? '奇域礼盒的 wire root 在本地全部样本中无任何字节证据：15 张真实地图 + 9042 份历史备份 + 宿主仓库 444 个 .gil 全量 UTF-8 搜索「礼盒」0 命中，且礼盒条目自带「描述内容」自由文本（配置过就会落地文本）。'
      : '关卡结算设置（结算界面类型 / 启用游戏内排名 / 排名数值比较顺序）本地无「已配置 vs 未配置」差分样本：10457 份快照（15 图 + 9042 备份 + 444 仓样本，去重后）全部为编辑器默认值，且该配置是纯枚举/布尔，无文本可定位。'
  return {
    schemaVersion: 1,
    kind: 'outer-system-not-supported',
    supported: false,
    system,
    code: UNPROVEN_OUTER_CODE[system],
    reason,
    evidence: [
      '真实存档：C:/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level（15 张地图）',
      '历史备份：同目录 .gsts/backups 下 9042 份 .bak 快照，root25.f2 恒 58B / f4 恒 23B',
      '宿主仓库：E:/h/genshin-ts 内 444 个 .gil 样本，root25.f2/f4 单一默认壳签名 ×408',
      'strings 扫描：「礼盒」命中 0；「排行榜/计分组」命中全部来自 root25 默认名与 root50 Lua 源码',
      '官方口径：docs/ui-tutorial/official-guide-concepts.md 7726-7830（奇域礼盒）/ 7653-7725（关卡结算）'
    ],
    nextStep:
      '请在编辑器里配置一次该功能（礼盒：新建 1 个礼盒并保存地图；结算：打开关卡设置-结算页签改「结算界面类型/启用游戏内排名/排名数值比较顺序」后保存地图），保存后重新跑本命令即可进入解码。'
  }
}

