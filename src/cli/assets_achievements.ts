import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import type { GstsConfig, GstsInjectConfig } from '../compiler/gsts_config.js'
import { resolveGilTarget, saveLevelDirOf, syncGilToTemp } from './gil_paths.js'
import {
  ACHIEVEMENT_ROOT,
  normalizeRarity,
  readAchievements,
  writeAchievements,
  type AchievementTable,
  type NormalAchievement
} from './gil_achievements.js'
import { prettyStableJson } from './static_assembly/json.js'

/**
 * 关卡成就（root25）资产命令。
 *
 *   gsts assets:achievements list [--gil <map>|--map-id <id>] [--format json]
 *   gsts assets:achievements apply --spec <file.json> [--output <file>|--write] [--format json]
 *
 * wire 规则见 `src/cli/gil_achievements.ts` 顶部注释（2026-11-29 四轮差分闭合）：
 * 普通成就 = 序号 / 名称 / 描述 / 隐藏 / 成就计数 / 稀有度；极致成就 = 序号 1 + 名称。
 * `apply` 只会重建 `root25.f3` 成就组，计分组与排行榜原样保留。
 */

type Command = 'list' | 'apply'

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
    if (a === 'list' || a === 'apply') {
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

function readSpec(file: string): AchievementTable {
  const text = fs.readFileSync(path.resolve(file), 'utf8').replace(/^\uFEFF/, '')
  const raw = JSON.parse(text) as Spec
  let image: Uint8Array | undefined
  if (raw.extreme?.image) {
    const imagePath = path.resolve(path.dirname(path.resolve(file)), String(raw.extreme.image))
    if (!fs.existsSync(imagePath)) throw new Error(`[error] extreme image not found: ${imagePath}`)
    image = new Uint8Array(fs.readFileSync(imagePath))
  }
  const extreme = {
    id: Number(raw.extreme?.id ?? 1),
    name: String(raw.extreme?.name ?? '').trim(),
    image
  }
  const normal: NormalAchievement[] = (raw.normal ?? []).map((entry) => ({
    id: Number(entry.id),
    name: String(entry.name ?? ''),
    desc: entry.desc ? String(entry.desc) : undefined,
    count: entry.count === undefined ? undefined : Number(entry.count),
    rarity: normalizeRarity(entry.rarity),
    hidden: entry.hidden === true ? true : undefined
  }))
  const flags: { f5?: number; f6?: number } = {}
  if (raw.flags?.f5 !== undefined) flags.f5 = Number(raw.flags.f5)
  if (raw.flags?.f6 !== undefined) flags.f6 = Number(raw.flags.f6)
  return { extreme, normal, flags }
}

const RARITY_LABEL: Record<string, string> = { gold: '耀金', silver: '星银', bronze: '辉铜' }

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

  if (args.command === 'list') {
    const table = readAchievements(src)
    log(`gil=${gilPath}`)
    log(`sourceSha256=${sourceHash}`)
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
          table
        })
      )
    }
    return
  }

  const table = readSpec(args.specPath!)
  const result = writeAchievements(src, table)
  const verify = readAchievements(result.bytes)
  const summary: Record<string, unknown> = {
    schemaVersion: 1,
    kind: 'achievements-apply',
    gil: gilPath,
    sourceSha256: sourceHash,
    candidateSha256: sha256(result.bytes),
    previousCount: result.previousCount,
    nextCount: verify.normal.length,
    extreme: verify.extreme,
    normal: verify.normal,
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
