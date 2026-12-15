import { buildFile, readUint32BE } from '../injector/binary.js'
import { emitWireMessage, parseWireMessage, type WireField } from './static_assembly/wire.js'

/**
 * 关卡成就（Achievement）资产读写。
 *
 * 规则来源（2026-11-29 四轮相邻快照差分 + 用户编辑器操作，地图 1073741834）：
 *   - 官方口径：`docs/ui-tutorial/official-guide-concepts.md` 7605–7655 —— 普通成就的编辑项只有
 *     **成就名称 / 序号 / 稀有度（耀金·星银·辉铜）/ 成就计数 / 成就描述**；图标只有极致成就有；
 *     极致成就在全部普通成就完成后自动达成，且要求至少 5 个普通成就并配好名称图片。
 *   - 容器：`root25`（计分/成就/排行榜三合一）→ `f3` = 成就组。组内：
 *     `f2` = 极致成就序号（实测 = 1）、`f3` = 极致成就名称、`f4[*]` = 普通成就、`f5`/`f6` = 成就开关
 *     （是否开启成就 / 允许房间内游玩结算成就，语义候选，本模块原样保留）。
 *   - 普通成就条目（字段号按观测升序）：
 *     `f1` 序号 · `f2` 名称 · `f4` 描述 · `f5` 隐藏（1=隐藏，缺省=可见）· `f6` 成就计数（默认 10）
 *     · `f7` 稀有度（**缺省 = 耀金**，1 = 星银，2 = 辉铜，与 proto3 默认值省略一致）。
 *   - 每关最多 5 个普通成就（含隐藏项，2026-12-15 用户确认），限制条目数而非序号。
 *   - 删除 = 从 `f4[*]` 移除整条记录，其余序号不重排；`root31` 的玩家进度按序号独立保存。
 *
 * 未闭合（fail closed）：`f3`（只在未编辑过的默认成就上出现过一次）、极致成就的图标字段
 * （编辑器上传本地图片，不在本模块写入范围）。
 */

export const ACHIEVEMENT_ROOT = 25
const ACHIEVEMENT_GROUP_FIELD = 3
const NORMAL_ENTRY_FIELD = 4
const EXTREME_ID_FIELD = 2
const EXTREME_NAME_FIELD = 3

export type AchievementRarity = 'gold' | 'silver' | 'bronze'

const RARITY_CODE: Record<AchievementRarity, number> = { gold: 0, silver: 1, bronze: 2 }
const RARITY_BY_CODE: Record<number, AchievementRarity> = { 0: 'gold', 1: 'silver', 2: 'bronze' }
const RARITY_ALIASES: Record<string, AchievementRarity> = {
  gold: 'gold',
  silver: 'silver',
  bronze: 'bronze',
  '耀金': 'gold',
  '星银': 'silver',
  '辉铜': 'bronze'
}

export type NormalAchievement = {
  /** 序号：节点图里 `setAchievementProgressTally` 的标识，自由可编辑，普通成就从 2 起（1 留给极致成就）。 */
  id: number
  name: string
  desc?: string
  hidden?: boolean
  /** 成就计数：玩家进度累加到该值即完成；编辑器默认 10。 */
  count?: number
  rarity?: AchievementRarity
}

/**
 * 成就表的 JSON 视图：**不含原始图片字节**。
 * 原始 `image` 是 Uint8Array，直接塞进 canonical JSON 会被当成 "0"/"1"... 对象展开
 * （1834 的 70KB 极致成就图标 = 7 万个键），所以 CLI 输出必须走本函数。
 */
export type AchievementTableJson = {
  extreme: { id: number; name: string; imageBytes?: number }
  normal: NormalAchievement[]
  flags: { f5?: number; f6?: number }
}

export function achievementTableJson(table: AchievementTable): AchievementTableJson {
  const extreme: AchievementTableJson['extreme'] = { id: table.extreme.id, name: table.extreme.name }
  if (table.extreme.imageBytes !== undefined) extreme.imageBytes = table.extreme.imageBytes
  return { extreme, normal: table.normal, flags: table.flags }
}

export type AchievementTable = {
  extreme: {
    id: number
    name: string
    /** 极致成就图标：编辑器把图片**内嵌**在 `root25.f3.f501`，以 latin1→UTF8 的「伪文本」形态存字节。 */
    image?: Uint8Array
    imageBytes?: number
  }
  normal: NormalAchievement[]
  /** 组内 f5 / f6（成就总开关与房间结算许可）原值，写回时原样保留。 */
  flags: { f5?: number; f6?: number }
}

export type AchievementWriteResult = {
  bytes: Uint8Array
  table: AchievementTable
  previousCount: number
}

function parse(data: Uint8Array): WireField[] | undefined {
  return parseWireMessage(data)
}

function payloadOf(bytes: Uint8Array): Uint8Array {
  return bytes.slice(20, -4)
}

function rebuild(bytes: Uint8Array, top: readonly WireField[]): Uint8Array {
  return buildFile(emitWireMessage(top), {
    schema: readUint32BE(bytes, 4),
    headTag: readUint32BE(bytes, 8),
    fileType: readUint32BE(bytes, 12),
    tailTag: readUint32BE(bytes, bytes.length - 4)
  })
}

function varintOf(fields: readonly WireField[] | undefined, no: number): number | undefined {
  const hit = fields?.find((f) => f.number === no && f.wire === 0)
  return hit ? (hit.value as number) : undefined
}

function textOf(fields: readonly WireField[] | undefined, no: number): string {
  const hit = fields?.find((f) => f.number === no && f.wire === 2)
  if (!hit || !(hit.value instanceof Uint8Array)) return ''
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(hit.value)
  } catch {
    return ''
  }
}

function messagesOf(fields: readonly WireField[] | undefined, no: number): Uint8Array[] {
  return (fields ?? [])
    .filter((f) => f.number === no && f.wire === 2)
    .map((f) => f.value as Uint8Array)
}

function textField(no: number, text: string): WireField {
  return { number: no, wire: 2, value: new Uint8Array(Buffer.from(text, 'utf8')) }
}

function varintField(no: number, value: number): WireField {
  return { number: no, wire: 0, value }
}

/** 读成就表；地图没有成就组时抛错（不静默返回空表，避免调用方以为「清零成功」）。 */
export function readAchievements(bytes: Uint8Array): AchievementTable {
  const top = parse(payloadOf(bytes))
  if (!top) throw new Error('[error] malformed GIL payload')
  const section = top.find((f) => f.number === ACHIEVEMENT_ROOT && f.wire === 2)
  if (!section || !(section.value instanceof Uint8Array)) {
    throw new Error(`[error] root ${ACHIEVEMENT_ROOT} (achievement container) not found`)
  }
  const rootFields = parse(section.value)
  const group = messagesOf(rootFields, ACHIEVEMENT_GROUP_FIELD)[0]
  if (!group) throw new Error('[error] achievement group (root25.f3) not found')
  const groupFields = parse(group)
  const entries = messagesOf(groupFields, NORMAL_ENTRY_FIELD)
  const normal: NormalAchievement[] = entries.map((entry) => {
    const fields = parse(entry)
    const rarityCode = varintOf(fields, 7) ?? 0
    // 可选字段不写 undefined 键：CLI 的 canonical JSON 输出遇到 undefined 会直接抛错
    // （assets:achievements list --format json 曾经因此崩溃）。
    const result: NormalAchievement = {
      id: varintOf(fields, 1) ?? 0,
      name: textOf(fields, 2),
      count: varintOf(fields, 6) ?? 10,
      rarity: RARITY_BY_CODE[rarityCode] ?? 'gold'
    }
    const desc = textOf(fields, 4)
    if (desc) result.desc = desc
    if ((varintOf(fields, 5) ?? 0) === 1) result.hidden = true
    return result
  })
  const extreme: AchievementTable['extreme'] = {
    id: varintOf(groupFields, EXTREME_ID_FIELD) ?? 1,
    name: textOf(groupFields, EXTREME_NAME_FIELD),
    ...readExtremeImage(groupFields)
  }
  const flags: AchievementTable['flags'] = {}
  const f5 = varintOf(groupFields, 5)
  const f6 = varintOf(groupFields, 6)
  if (f5 !== undefined) flags.f5 = f5
  if (f6 !== undefined) flags.f6 = f6
  return { extreme, normal, flags }
}

/**
 * 极致成就图标：`root25.f3.f501` 是**图片原始字节经 latin1→UTF8 变换后的「伪文本」**
 * （2026-11-29 用户上传后差分实证：106,066 B 的 wire 反变换回 70,005 B 的合法 JPEG）。
 * 独立函数方便 CLI 打印诊断，不把这段变换藏进大函数。
 */
function readExtremeImage(groupFields: readonly WireField[] | undefined): {
  image?: Uint8Array
  imageBytes?: number
} {
  const hit = (groupFields ?? []).find((f) => f.number === 501 && f.wire === 2)
  if (!hit || !(hit.value instanceof Uint8Array) || hit.value.length === 0) return {}
  const text = Buffer.from(hit.value).toString('utf8')
  const raw = Buffer.from(text, 'latin1')
  return { image: new Uint8Array(raw), imageBytes: raw.length }
}

/** 原始图片字节 → 编辑器在 wire 里存的那种「latin1 当文本再 UTF8 编码」的形态。 */
export function encodeExtremeImage(image: Uint8Array): Uint8Array {
  const text = Buffer.from(image).toString('latin1')
  return new Uint8Array(Buffer.from(text, 'utf8'))
}

export function normalizeRarity(value: string | undefined): AchievementRarity {
  if (!value) return 'gold'
  const hit = RARITY_ALIASES[value.trim().toLowerCase()]
  if (!hit) throw new Error(`[error] unknown achievement rarity: ${value} (gold|silver|bronze)`)
  return hit
}

const ENTRY_KNOWN_FIELDS = new Set([1, 2, 4, 5, 6, 7])

function encodeEntry(entry: NormalAchievement, extraFields: readonly WireField[] = []): Uint8Array {
  const fields: WireField[] = [varintField(1, entry.id), textField(2, entry.name)]
  if (entry.desc && entry.desc.length > 0) fields.push(textField(4, entry.desc))
  if (entry.hidden) fields.push(varintField(5, 1))
  const count = entry.count ?? 10
  fields.push(varintField(6, count))
  const code = RARITY_CODE[entry.rarity ?? 'gold'] ?? 0
  if (code !== 0) fields.push(varintField(7, code))
  // 条目里的未知字段（例如默认成就的 f3）原样跟在末尾：写回不静默丢编辑器私有位。
  fields.push(...extraFields)
  return emitWireMessage(fields)
}

/** 把地图现值里「序号 → 未知字段」抽出来，供写回时按序号回填。 */
function previousEntryExtras(groupFields: readonly WireField[] | undefined): Map<number, WireField[]> {
  const extras = new Map<number, WireField[]>()
  for (const entryBytes of messagesOf(groupFields, NORMAL_ENTRY_FIELD)) {
    const fields = parse(entryBytes) ?? []
    const id = varintOf(fields, 1)
    if (id === undefined) continue
    extras.set(
      id,
      fields.filter((field) => !ENTRY_KNOWN_FIELDS.has(field.number))
    )
  }
  return extras
}

/** 序号上限：节点图里序号按 32 位有符号 int 传递，超过 int32 上限没有 wire 证据可支持。 */
export const ACHIEVEMENT_ID_MAX = 2147483647

/**
 * 成就计数上限：与序号同口径（节点图计数走 32 位 int）。
 * 不加这条会**静默写坏**：spec 里 count=1e20 能通过 Number.isInteger，
 * encodeVarint 的 `value >>> 0` 会把它截断成 uint32 落盘（实测 1e20 → 1661992960）。
 */
export const ACHIEVEMENT_COUNT_MAX = 2147483647

export function validateAchievementTable(table: AchievementTable): void {
  if (!table.extreme || !table.extreme.name?.trim()) {
    throw new Error('[error] extreme achievement name is required')
  }
  if (!Number.isSafeInteger(table.extreme.id) || table.extreme.id < 1) {
    throw new Error('[error] extreme achievement id must be an integer >= 1')
  }
  if (table.extreme.id > ACHIEVEMENT_ID_MAX) {
    throw new Error(
      `[error] extreme achievement id must be <= ${ACHIEVEMENT_ID_MAX} (int32, got ${table.extreme.id})`
    )
  }
  // 开关位是布尔语义（是否开启成就 / 允许房间内结算）；非 0/1 的值写进去只会变成编辑器看不懂的字节。
  for (const [name, value] of [
    ['f5', table.flags?.f5],
    ['f6', table.flags?.f6]
  ] as const) {
    if (value !== undefined && value !== 0 && value !== 1) {
      throw new Error(`[error] achievement flags.${name} must be 0 or 1 (got ${value})`)
    }
  }
  const ids = new Set<number>()
  for (const entry of table.normal) {
    if (!Number.isInteger(entry.id) || entry.id < 2) {
      throw new Error(`[error] normal achievement id must be an integer >= 2 (got ${entry.id})`)
    }
    if (!Number.isSafeInteger(entry.id) || entry.id > ACHIEVEMENT_ID_MAX) {
      throw new Error(
        `[error] normal achievement id must be <= ${ACHIEVEMENT_ID_MAX} (int32, got ${entry.id})`
      )
    }
    if (entry.id === table.extreme.id) {
      throw new Error(`[error] achievement id ${entry.id} collides with the extreme achievement`)
    }
    if (ids.has(entry.id)) throw new Error(`[error] duplicated achievement id ${entry.id}`)
    ids.add(entry.id)
    if (!entry.name?.trim()) throw new Error(`[error] achievement ${entry.id} has empty name`)
    const count = entry.count ?? 10
    if (!Number.isSafeInteger(count) || count < 1 || count > ACHIEVEMENT_COUNT_MAX) {
      throw new Error(
        `[error] achievement ${entry.id} count must be an integer in 1..${ACHIEVEMENT_COUNT_MAX} (int32, got ${count})`
      )
    }
  }
}

/**
 * 写成就表：**只重建 `root25.f3` 成就组**，计分组（f2）、排行榜（f4）与组内未知字段原样保留。
 */
function groupFieldBytes(rootFields: readonly WireField[] | undefined): WireField[] | undefined {
  const hit = (rootFields ?? []).find(
    (field) => field.number === ACHIEVEMENT_GROUP_FIELD && field.wire === 2
  )
  return hit ? parse(hit.value as Uint8Array) : undefined
}

export function writeAchievements(bytes: Uint8Array, input: AchievementTable): AchievementWriteResult {
  validateAchievementTable(input)
  const previous = readAchievements(bytes)
  // 开关位（f5/f6）spec 里没给就沿用地图现值——否则会把「是否开启成就 / 允许房间内结算」静默清零。
  const flags = {
    f5: input.flags.f5 ?? previous.flags.f5,
    f6: input.flags.f6 ?? previous.flags.f6
  }
  const extraFlags: WireField[] = []
  if (flags.f5 !== undefined) extraFlags.push(varintField(5, flags.f5))
  if (flags.f6 !== undefined) extraFlags.push(varintField(6, flags.f6))
  const table: AchievementTable = {
    extreme: { id: input.extreme.id, name: input.extreme.name.trim(), image: input.extreme.image },
    normal: input.normal.map((entry) => ({ ...entry, name: entry.name.trim() })),
    flags
  }

  const top = parse(payloadOf(bytes))
  if (!top) throw new Error('[error] malformed GIL payload')
  const sectionIndex = top.findIndex((f) => f.number === ACHIEVEMENT_ROOT && f.wire === 2)
  if (sectionIndex < 0) throw new Error(`[error] root ${ACHIEVEMENT_ROOT} not found`)
  const section = top[sectionIndex]
  const rootFields = parse(section.value as Uint8Array)
  if (!rootFields) throw new Error('[error] malformed root25 container')

  const previousGroupFields = groupFieldBytes(rootFields)
  const entryExtras = previousEntryExtras(previousGroupFields)
  const group: WireField[] = [
    varintField(EXTREME_ID_FIELD, table.extreme.id),
    textField(EXTREME_NAME_FIELD, table.extreme.name)
  ]
  for (const entry of table.normal) {
    group.push({
      number: NORMAL_ENTRY_FIELD,
      wire: 2,
      value: encodeEntry(entry, entryExtras.get(entry.id))
    })
  }
  group.push(...extraFlags)
  // 极致成就图标：spec 没给就沿用地图现值（不能因为「没提到」就把玩家配好的图片清掉）。
  const image = table.extreme.image ?? previous.extreme.image
  if (image && image.length > 0) {
    group.push({ number: 501, wire: 2, value: encodeExtremeImage(image) })
  }
  // 组内其余字段（编辑器私有位 / 未来新增）原样追加，避免写回时静默丢失。
  // 注意取的是**成就组自己的字段**：root25 层的未知字段留在 root25 层，混进组里会变成重复写。
  const known = new Set([EXTREME_ID_FIELD, EXTREME_NAME_FIELD, NORMAL_ENTRY_FIELD, 5, 6, 501])
  group.push(...(previousGroupFields ?? []).filter((f) => !known.has(f.number)))

  const nextRootFields: WireField[] = []
  const groupBytes = emitWireMessage(group)
  let replaced = false
  for (const field of rootFields ?? []) {
    if (!replaced && field.number === ACHIEVEMENT_GROUP_FIELD && field.wire === 2) {
      nextRootFields.push({ number: ACHIEVEMENT_GROUP_FIELD, wire: 2, value: groupBytes })
      replaced = true
    } else nextRootFields.push(field)
  }
  if (!replaced) throw new Error('[error] achievement group (root25.f3) not found')

  // 未知字段保留断言：除成就组 f3 之外，root25 的每个字段（计分组 f2 / 排行榜 f4 / 未来字段）
  // 必须逐字节不变。写入路径只允许替换 f3，静默丢字段要当场炸掉。
  const encodeHex = (fields: readonly WireField[]): string[] =>
    fields
      .filter((f) => f.number !== ACHIEVEMENT_GROUP_FIELD)
      .map((f) => Buffer.from(emitWireMessage([f])).toString('hex'))
  const beforeOther = encodeHex(rootFields ?? [])
  const afterOther = encodeHex(nextRootFields)
  if (beforeOther.length !== afterOther.length) {
    throw new Error('[error] root25 field count changed while replacing the achievement group')
  }
  for (let i = 0; i < beforeOther.length; i++) {
    if (beforeOther[i] !== afterOther[i]) {
      throw new Error('[error] root25 non-achievement field changed while replacing the achievement group')
    }
  }

  const nextTop = top.map((field, index) =>
    index === sectionIndex
      ? { number: field.number, wire: 2, value: emitWireMessage(nextRootFields) }
      : field
  )
  return {
    bytes: rebuild(bytes, nextTop),
    table,
    previousCount: previous.normal.length
  }
}
