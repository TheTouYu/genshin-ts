import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import type { GstsConfig, GstsInjectConfig } from '../compiler/gsts_config.js'
import { resolveGilTarget, saveLevelDirOf, syncGilToTemp } from './gil_paths.js'
import {
  ACHIEVEMENT_ROOT,
  achievementTableJson,
  normalizeRarity,
  readAchievements,
  writeAchievements,
  type AchievementTable,
  type NormalAchievement
} from './gil_achievements.js'
import { readRoot25Raw, type RawFieldView, type Root25RawView } from './gil_outer_systems.js'
import { prettyStableJson } from './static_assembly/json.js'

/**
 * 关卡成就（root25）资产命令。
 *
 *   gsts assets:achievements list [--gil <map>|--map-id <id>] [--format json]
 *   gsts assets:achievements raw [--gil <map>|--map-id <id>] [--format json]
 *   gsts assets:achievements apply --spec <file.json> [--output <file>|--write] [--format json]
 *
 * wire 规则见 `src/cli/gil_achievements.ts` 顶部注释（2026-11-29 四轮差分闭合）：
 * 普通成就 = 序号 / 名称 / 描述 / 隐藏 / 成就计数 / 稀有度；极致成就 = 序号 1 + 名称。
 * `apply` 只会重建 `root25.f3` 成就组，计分组与排行榜原样保留。
 */

type Command = 'list' | 'apply' | 'raw'

type Args = {
  command: Command
  gilPath?: string
  mapId?: number
  specPath?: string
  outputPath?: string
  write: boolean
  format: 'text' | 'json'
}

function usage(code = 1): never {
  const text = [
    'usage:',
    '  gsts assets:achievements list [--gil <map>|--map-id <id>] [--format json]',
    '  gsts assets:achievements raw [--gil <map>|--map-id <id>] [--format json]',
    '  gsts assets:achievements apply --spec <file.json> [--output <file>|--write]',
    '                                      [--gil <map>|--map-id <id>] [--format json]',
    '',
    'spec 形状（id 序号：普通成就 >= 2，1 留给极致成就）：',
    '  { "extreme": { "id": 1, "name": "极致成就", "image": "extreme.jpg" },',
    '    "normal": [ { "id": 2, "name": "初见", "desc": "第一次开始一局。",',
    '                  "count": 1, "rarity": "bronze", "hidden": false } ] }',
    '',
    'rarity: gold(耀金，缺省) | silver(星银) | bronze(辉铜)；count 缺省 10；hidden 缺省 false。',
    'image: 极致成就图标（jpg/png 路径，相对 spec 文件）；省略 = 保留地图里已有的图。',
    '序号: 普通成就 id 必须是 2..2147483647 的整数（int32 上限，节点图 int 口径）；极致成就 id >= 1。',
    'spec 只认白名单键（extreme/normal/flags, id/name/image, id/name/desc/count/rarity/hidden, f5/f6），',
    '多余键 fail-closed 报错，不会静默忽略。',
    'raw: root25 计分组(f2)/成就(f3)/排行榜(f4) 的裸结构 + 原值（字段语义未解码，只读）。',
    'common: --gil <file> | --map-id <id>; --output <file> 出候选; --write 备份后写回并同步 Temp。'
  ].join('\n')
  if (code === 0) {
    console.log(text)
    process.exit(0)
  }
  console.error(text)
  process.exit(code)
}

function parseArgs(argv: readonly string[]): Args {
  let command: Command | undefined
  let gilPath: string | undefined
  let mapId: number | undefined
  let specPath: string | undefined
  let outputPath: string | undefined
  let write = false
  let format: 'text' | 'json' = 'text'

  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === 'list' || a === 'apply' || a === 'raw') {
      if (command) usage()
      command = a
    } else if (a === '--gil') gilPath = argv[++i]
    else if (a === '--map-id') mapId = Number(argv[++i])
    else if (a === '--spec') specPath = argv[++i]
    else if (a === '--output') outputPath = argv[++i]
    else if (a === '--write') write = true
    else if (a === '--format') {
      const v = argv[++i]
      if (v !== 'text' && v !== 'json') usage()
      format = v
    } else if (a === '--help' || a === '-h') usage(0)
    else usage()
  }

  const cmd = command ?? 'list'
  if (cmd === 'apply') {
    if (!specPath) usage()
    if (write && outputPath) throw new Error('[error] --write and --output are mutually exclusive')
  }
  return {
    command: cmd,
    gilPath,
    mapId: Number.isFinite(mapId) ? mapId : undefined,
    specPath,
    outputPath,
    write,
    format
  }
}

function resolveGilPath(args: Args, cfg: GstsConfig | undefined): string {
  if (args.gilPath) return path.resolve(args.gilPath)
  const inject: GstsInjectConfig = { ...(cfg?.inject ?? {}) }
  const mapId = args.mapId ?? inject.mapId
  if (mapId === undefined) throw new Error('[error] mapId required; use --gil or --map-id')
  return resolveGilTarget({ ...inject, mapId }).gilPath
}

function sha256(b: Uint8Array): string {
  return createHash('sha256').update(Buffer.from(b)).digest('hex')
}

type SpecEntry = {
  id?: number
  name?: string
  desc?: string
  count?: number
  rarity?: string
  hidden?: boolean
}

type Spec = {
  extreme?: { id?: number; name?: string; image?: string }
  normal?: SpecEntry[]
  /** 成就组开关（原版 1834：f5=1 开启成就 / f6=1 允许房间内结算）；spec 未给则沿用地图现值 */
  flags?: { f5?: number; f6?: number }
}

// spec 采用**已知键白名单**：多余的键 fail-closed 报错，而不是静默忽略。
// 理由：拼错键名（"rarityy"）静默忽略会写成错误成就表且退出码 0，属于假绿。
const SPEC_KEYS = ['extreme', 'normal', 'flags'] as const
const EXTREME_KEYS = ['id', 'name', 'image'] as const
const ENTRY_KEYS = ['id', 'name', 'desc', 'count', 'rarity', 'hidden'] as const
const FLAGS_KEYS = ['f5', 'f6'] as const

function assertSpecObject(value: unknown, where: string): Record<string, unknown> {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    throw new Error(`[error] ${where} must be a JSON object`)
  }
  return value as Record<string, unknown>
}

function assertKnownKeys(
  object: Record<string, unknown>,
  allowed: readonly string[],
  where: string
): void {
  const unknown = Object.keys(object).filter((key) => !allowed.includes(key))
  if (unknown.length > 0) {
    throw new Error(
      `[error] unknown ${where} key(s): ${unknown.join(', ')} (allowed: ${allowed.join(', ')})`
    )
  }
}

function requireString(value: unknown, where: string): string {
  if (typeof value !== 'string') throw new Error(`[error] ${where} must be a string`)
  return value
}

function requireInteger(value: unknown, where: string): number {
  // Number.isSafeInteger：1e20 这类「整数值的浮点」能过 Number.isInteger，
  // 但写 wire 时会被 >>>0 截断成 uint32（静默写坏），这里直接拒。
  if (typeof value !== 'number' || !Number.isSafeInteger(value)) {
    throw new Error(`[error] ${where} must be a safe integer`)
  }
  return value
}

function readSpec(file: string): AchievementTable {
  const text = fs.readFileSync(path.resolve(file), 'utf8').replace(/^\uFEFF/, '')
  let parsed: unknown
  try {
    parsed = JSON.parse(text)
  } catch (error) {
    throw new Error(
      `[error] spec is not valid JSON: ${error instanceof Error ? error.message : String(error)}`
    )
  }
  const raw = assertSpecObject(parsed, 'spec')
  assertKnownKeys(raw, SPEC_KEYS, 'spec')

  const rawExtreme =
    raw.extreme === undefined ? undefined : assertSpecObject(raw.extreme, 'spec.extreme')
  if (rawExtreme) assertKnownKeys(rawExtreme, EXTREME_KEYS, 'spec.extreme')

  const rawEntries = raw.normal === undefined ? [] : raw.normal
  if (!Array.isArray(rawEntries)) throw new Error('[error] spec.normal must be an array')
  const entries = rawEntries.map((item, index) => {
    const entry = assertSpecObject(item, `spec.normal[${index}]`)
    assertKnownKeys(entry, ENTRY_KEYS, `spec.normal[${index}]`)
    return entry
  })

  const rawFlags = raw.flags === undefined ? undefined : assertSpecObject(raw.flags, 'spec.flags')
  if (rawFlags) assertKnownKeys(rawFlags, FLAGS_KEYS, 'spec.flags')

  let image: Uint8Array | undefined
  if (rawExtreme?.image !== undefined) {
    const imageRel = requireString(rawExtreme.image, 'spec.extreme.image')
    const imagePath = path.resolve(path.dirname(path.resolve(file)), imageRel)
    if (!fs.existsSync(imagePath)) throw new Error(`[error] extreme image not found: ${imagePath}`)
    image = new Uint8Array(fs.readFileSync(imagePath))
  }
  const extreme = {
    id:
      rawExtreme?.id === undefined ? 1 : requireInteger(rawExtreme.id, 'spec.extreme.id'),
    name:
      rawExtreme?.name === undefined ? '' : requireString(rawExtreme.name, 'spec.extreme.name').trim(),
    image
  }
  const normal: NormalAchievement[] = entries.map((entry, index) => {
    const where = `spec.normal[${index}]`
    const result: NormalAchievement = {
      id: requireInteger(entry.id, `${where}.id`),
      name: requireString(entry.name, `${where}.name`).trim()
    }
    if (entry.desc !== undefined) result.desc = requireString(entry.desc, `${where}.desc`)
    if (entry.count !== undefined) result.count = requireInteger(entry.count, `${where}.count`)
    if (entry.rarity !== undefined) result.rarity = normalizeRarity(requireString(entry.rarity, `${where}.rarity`))
    if (entry.hidden !== undefined) {
      if (typeof entry.hidden !== 'boolean') throw new Error(`[error] ${where}.hidden must be a boolean`)
      if (entry.hidden) result.hidden = true
    }
    return result
  })
  const flags: { f5?: number; f6?: number } = {}
  if (rawFlags?.f5 !== undefined) flags.f5 = requireInteger(rawFlags.f5, 'spec.flags.f5')
  if (rawFlags?.f6 !== undefined) flags.f6 = requireInteger(rawFlags.f6, 'spec.flags.f6')
  return { extreme, normal, flags }
}
const RARITY_LABEL: Record<string, string> = { gold: '耀金', silver: '星银', bronze: '辉铜' }

function rawValueText(field: RawFieldView): string {
  const parts: string[] = []
  if (field.uint64 !== undefined) parts.push(String(field.uint64))
  if (field.int64 !== undefined) parts.push(`(int64 ${field.int64})`)
  if (field.text !== undefined) parts.push(`"${field.text}"`)
  if (field.hex !== undefined) parts.push(`hex=${field.hex}${field.length && field.length > 32 ? '…' : ''}`)
  if (field.length !== undefined) parts.push(`${field.length}B`)
  return parts.join(' ')
}

/** root25 裸结构的文本渲染（只读证据用；嵌套只展开 message 层）。 */
function rawFieldLines(fields: readonly RawFieldView[], indent: string): string[] {
  const lines: string[] = []
  for (const field of fields) {
    lines.push(`${indent}f${field.number} (wire ${field.wire}) ${rawValueText(field)}`.trimEnd())
    if (field.message) lines.push(...rawFieldLines(field.message, indent + '  '))
  }
  return lines
}

function outerSummaryLine(raw: Root25RawView): string {
  const parts = raw.sections.map(
    (section) => `${section.label} f${section.field}=${section.present ? `${section.bytes}B` : '缺失'}`
  )
  return `外围系统 root25：${raw.present ? `${raw.bytes}B` : '缺失'} · ${parts.join(' · ')}`
}

async function execute(argv: readonly string[], cfg: GstsConfig | undefined): Promise<void> {
  const args = parseArgs(argv)
  const gilPath = resolveGilPath(args, cfg)
  if (!fs.existsSync(gilPath) || !fs.statSync(gilPath).isFile()) {
    throw new Error(`[error] gil not found: ${gilPath}`)
  }
  const src = new Uint8Array(fs.readFileSync(gilPath))
  const sourceHash = sha256(src)
  const json = args.format === 'json'
  const log = (s: string) => (json ? console.error(s) : console.log(s))

  if (args.command === 'raw') {
    // 只读证据面：root25 的 f2/f3/f4 裸结构。存在非默认样本前不给字段语义、不做写入。
    const raw = readRoot25Raw(src)
    log(`gil=${gilPath}`)
    log(`sourceSha256=${sourceHash}`)
    log(outerSummaryLine(raw))
    for (const section of raw.sections) {
      log(`  ${section.label} f${section.field}：${section.present ? `${section.bytes}B` : '缺失'}`)
      for (const line of rawFieldLines(section.fields, '    ')) log(line)
    }
    if (raw.unknownFields.length > 0) {
      log('  未知 root25 字段（写回时必须原样保留）：')
      for (const line of rawFieldLines(raw.unknownFields, '    ')) log(line)
    }
    if (json) {
      process.stdout.write(
        prettyStableJson({
          schemaVersion: 1,
          kind: 'achievements-raw-root25',
          gil: gilPath,
          sourceSha256: sourceHash,
          root25: raw
        })
      )
    }
    return
  }

  if (args.command === 'list') {
    const table = readAchievements(src)
    const outer = readRoot25Raw(src)
    log(`gil=${gilPath}`)
    log(`sourceSha256=${sourceHash}`)
    log(outerSummaryLine(outer))
    log(`成就容器 root${ACHIEVEMENT_ROOT}：普通成就 ${table.normal.length} 条 + 极致成就 1 条`)
    log(
      `极致成就 #${table.extreme.id} ${table.extreme.name || '(未命名)'}` +
        (table.extreme.imageBytes ? ` · 图标 ${table.extreme.imageBytes}B` : ' · 图标 未配置') +
        (table.flags.f5 === undefined ? '' : ` · 开关 f5=${table.flags.f5}`) +
        (table.flags.f6 === undefined ? '' : ` · 房间结算 f6=${table.flags.f6}`)
    )
    for (const entry of table.normal) {
      log(
        `  #${entry.id} ${entry.name}${entry.hidden ? '（隐藏）' : ''} ` +
          `计数=${entry.count ?? 10} 稀有度=${RARITY_LABEL[entry.rarity ?? 'gold']} ` +
          `描述=${entry.desc ? `"${entry.desc}"` : '-'}`
      )
    }
    if (json) {
      process.stdout.write(
        prettyStableJson({
          schemaVersion: 1,
          kind: 'achievements-list',
          gil: gilPath,
          sourceSha256: sourceHash,
          outer: {
            present: outer.present,
            bytes: outer.bytes,
            sections: outer.sections.map((section) => ({
              field: section.field,
              label: section.label,
              present: section.present,
              bytes: section.bytes
            })),
            unknownFields: outer.unknownFields
          },
          table: achievementTableJson(table)
        })
      )
    }
    return
  }

  const table = readSpec(args.specPath!)
  const result = writeAchievements(src, table)
  const verify = readAchievements(result.bytes)
  const verifyJson = achievementTableJson(verify)
  const summary: Record<string, unknown> = {
    schemaVersion: 1,
    kind: 'achievements-apply',
    gil: gilPath,
    sourceSha256: sourceHash,
    candidateSha256: sha256(result.bytes),
    previousCount: result.previousCount,
    nextCount: verifyJson.normal.length,
    extreme: verifyJson.extreme,
    normal: verifyJson.normal,
    verified: true
  }
  log(
    `成就表 ${result.previousCount} → ${verify.normal.length} 条；极致成就 #${verify.extreme.id} ` +
      `${verify.extreme.name}`
  )
  for (const entry of verify.normal) {
    log(
      `  #${entry.id} ${entry.name}${entry.hidden ? '（隐藏）' : ''} 计数=${entry.count ?? 10} ` +
        `稀有度=${RARITY_LABEL[entry.rarity ?? 'gold']}`
    )
  }
  const outerAfter = readRoot25Raw(result.bytes)
  log(`计分组/排行榜：${outerSummaryLine(outerAfter)}（只替换成就组 f3，其余字段逐字节保留）`)
  log(`candidateSha256=${sha256(result.bytes)} (回读校验 PASS)`)
  if (args.outputPath) {
    const abs = path.resolve(args.outputPath)
    fs.writeFileSync(abs, result.bytes)
    summary.candidate = abs
    log(`candidate=${abs}`)
  } else if (args.write) {
    const backupDir = path.join(saveLevelDirOf(gilPath), '.gsts', 'backups')
    fs.mkdirSync(backupDir, { recursive: true })
    const bak = path.join(
      backupDir,
      `${path.basename(gilPath)}.${new Date().toISOString().replace(/[:.]/g, '-')}.bak`
    )
    fs.copyFileSync(gilPath, bak)
    fs.writeFileSync(gilPath, result.bytes)
    const tempPath = syncGilToTemp(saveLevelDirOf(gilPath), path.basename(gilPath))
    summary.backup = bak
    summary.writePerformed = true
    if (tempPath) summary.temp = tempPath
    log(`backup=${bak}`)
    log('writePerformed=true')
    log(tempPath ? `temp=${tempPath}` : 'temp=null (Temp 目录不存在，未同步)')
  } else {
    summary.previewOnly = true
    log('preview only; use --write to apply after backup, or --output for a candidate')
  }
  if (json) process.stdout.write(prettyStableJson(summary))
}

export async function runAssetsAchievements(
  argv: readonly string[] = process.argv.slice(2),
  cfg?: GstsConfig
): Promise<void> {
  try {
    await execute(argv, cfg)
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error)
    console.error(message.startsWith('[error]') ? message : `[error] ${message}`)
    process.exitCode = 1
  }
}
