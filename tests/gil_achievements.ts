// root25 外围系统：成就表 read/write + 计分组/排行榜裸结构只读骨架（gsts assets:achievements）。
//
// 覆盖（2026-12-10）：
//   - 编辑器默认壳 root25（131B，来自真实地图 1073741892 的字节快照）解析：默认成就 1 条 + 默认计分组 58B + 默认排行榜 23B；
//   - 计分组默认分值精确 int64 解码：f2=20 / f3=-5 / f5=-20（wire.ts 的 32 位 varint 会把它读成 -5/-4，本模块自带 BigInt 解码器）；
//   - list --format json 曾因 canonical JSON 不支持 undefined 崩溃 + 极致成就图标 Uint8Array 会被铺成 7 万个键 → 回归断言 JSON 安全；
//   - 写回：只替换 root25.f3，计分组 f2 / 排行榜 f4 / 未知 root25 字段 / 组内未知字段 / 条目未知字段（默认成就 f3）逐字节或原值保留；
//   - 负例：序号 <2 / 重复序号 / 与极致成就撞号 / 空名 / 计数 <1 / 极致成就空名 / 无 root25 / 无成就组 / 坏 payload；
//   - CLI 端到端（合成临时存档目录，不碰真实地图）：list / raw / apply --write（备份 + Temp 同步 + 回读）。
//
// 运行：npx tsx tests/gil_achievements.ts

import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

import { buildFile } from '../src/injector/binary.js'
import { emitWireMessage, parseWireMessage, type WireField } from '../src/cli/static_assembly/wire.js'
import {
  achievementTableJson,
  encodeExtremeImage,
  normalizeRarity,
  readAchievements,
  writeAchievements,
  type AchievementTable
} from '../src/cli/gil_achievements.js'
import { readRoot25Raw } from '../src/cli/gil_outer_systems.js'
import { prettyStableJson } from '../src/cli/static_assembly/json.js'

const REPO = path.resolve(import.meta.dirname, '..')
const TSX = path.join(REPO, 'node_modules', 'tsx', 'dist', 'cli.mjs')
const GSTS = path.join(REPO, 'src', 'cli', 'gsts.ts')
const GSTS_HEADER = { schema: 1, headTag: 0x326, fileType: 2, tailTag: 0x679 }
const MAP_ID = 1073741901
const PLAYER_ID = 110170759

// 真实地图 1073741892 的 root25 载荷（131B，编辑器默认壳：默认计分组 + 默认成就 + 默认排行榜）。
const DEFAULT_ROOT25_HEX =
  '123aaa1f370801101418fbffffffffffffffff0128ecffffffffffffffff01aa1f080102030405060708b21f0fe9bb98e8aea4e8aea1e58886e7bb84' +
  '1a2c10011a12e9bb98e8aea4e69e81e887b4e68890e5b0b122140802120ce9bb98e8aea4e68890e5b0b11801300a' +
  '22171a150801220fe9bb98e8aea4e68e92e8a18ce6a69c3001'

const PASSED: string[] = []
let FAILED = 0

function check(name: string, fn: () => void): void {
  try {
    fn()
    PASSED.push(name)
    console.log('PASS ' + name)
  } catch (error) {
    FAILED++
    console.log('FAIL ' + name)
    console.log('     ' + (error instanceof Error ? error.message : String(error)))
  }
}

function hexToBytes(hex: string): Uint8Array {
  return new Uint8Array(Buffer.from(hex, 'hex'))
}

function varintField(no: number, value: number): WireField {
  return { number: no, wire: 0, value }
}

function textField(no: number, text: string): WireField {
  return { number: no, wire: 2, value: new Uint8Array(Buffer.from(text, 'utf8')) }
}

function messageField(no: number, bytes: Uint8Array): WireField {
  return { number: no, wire: 2, value: bytes }
}

/** 造一张合成地图 .gil（不依赖真实存档）。 */
function buildSyntheticGil(root25Payload?: Uint8Array, extraRoots: WireField[] = []): Uint8Array {
  const roots: WireField[] = [varintField(1, MAP_ID)]
  if (root25Payload) roots.push(messageField(25, root25Payload))
  roots.push(messageField(3, new Uint8Array(0)))
  roots.push(...extraRoots)
  return buildFile(emitWireMessage(roots), GSTS_HEADER)
}

function topFields(gil: Uint8Array): WireField[] {
  const top = parseWireMessage(gil.slice(20, -4))
  assert.ok(top, 'GIL payload must parse')
  return top
}

function root25PayloadOf(gil: Uint8Array): Uint8Array | undefined {
  const hit = topFields(gil).find((field) => field.number === 25 && field.wire === 2)
  return hit ? (hit.value as Uint8Array) : undefined
}

/** root25 内某个 section 的载荷（f2 计分组 / f3 成就 / f4 排行榜）。 */
function sectionPayload(gil: Uint8Array, fieldNo: number): Uint8Array | undefined {
  const root25 = root25PayloadOf(gil)
  if (!root25) return undefined
  const hit = (parseWireMessage(root25) ?? []).find(
    (field) => field.number === fieldNo && field.wire === 2
  )
  return hit ? (hit.value as Uint8Array) : undefined
}

function sha256File(file: string): string {
  return createHash('sha256').update(fs.readFileSync(file)).digest('hex')
}

function hexOf(bytes: Uint8Array | undefined): string | undefined {
  return bytes ? Buffer.from(bytes).toString('hex') : undefined
}

function expectThrow(fn: () => unknown, substr: string): void {
  let message: string | undefined
  try {
    fn()
  } catch (error) {
    message = error instanceof Error ? error.message : String(error)
  }
  assert.ok(message !== undefined, `expected throw containing "${substr}", got no throw`)
  assert.ok(
    message.includes(substr),
    `expected error containing "${substr}", got: ${message}`
  )
}

function sampleTable(): AchievementTable {
  return {
    extreme: { id: 1, name: '提瓦特之巅' },
    normal: [
      { id: 2, name: '初来乍到', desc: '第一次开始一局游戏。', count: 1, rarity: 'bronze' },
      { id: 3, name: '积少成多', desc: '累计消掉 10 行方块。', count: 10, rarity: 'bronze' },
      { id: 4, name: '四行归元', desc: '完成一次四消。', count: 1, rarity: 'silver', hidden: true }
    ],
    flags: { f5: 1, f6: 1 }
  }
}

// ───────────────────────── 1. 默认壳解析 ─────────────────────────

check('default root25: 默认成就 1 条，无 flags', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const table = readAchievements(gil)
  assert.equal(table.normal.length, 1)
  assert.equal(table.normal[0].id, 2)
  assert.equal(table.normal[0].name, '默认成就')
  assert.equal(table.normal[0].count, 10)
  assert.equal(table.normal[0].rarity, 'gold')
  assert.equal('desc' in table.normal[0], false, 'undefined desc must not be an own key')
  assert.equal('hidden' in table.normal[0], false, 'undefined hidden must not be an own key')
  assert.equal(table.extreme.id, 1)
  assert.equal(table.extreme.name, '默认极致成就')
  assert.deepEqual(table.flags, {})
})

check('default root25: 计分组/排行榜默认壳 58B/23B', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const raw = readRoot25Raw(gil)
  assert.equal(raw.present, true)
  assert.equal(raw.bytes, 131)
  const byField = new Map(raw.sections.map((section) => [section.field, section]))
  assert.equal(byField.get(2)?.present, true)
  assert.equal(byField.get(2)?.bytes, 58)
  assert.equal(byField.get(3)?.bytes, 44)
  assert.equal(byField.get(4)?.bytes, 23)
  assert.equal(raw.unknownFields.length, 0)
})

check('raw 计分组默认分值精确 int64：f2=20 / f3=-5 / f5=-20', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const raw = readRoot25Raw(gil)
  const scoring = raw.sections.find((section) => section.field === 2)
  assert.ok(scoring?.fields[0]?.message, 'root25.f2.f501 record must decode as message')
  const record = scoring.fields[0].message!
  const byNo = new Map(record.map((field) => [field.number, field]))
  assert.equal(byNo.get(1)?.uint64, 1)
  assert.equal(byNo.get(2)?.uint64, 20)
  // 关键：共享 wire.ts 的 32 位 varint 会读成 -5/-4，这里必须是精确 int64。
  assert.equal(byNo.get(3)?.int64, -5)
  assert.equal(byNo.get(5)?.int64, -20)
  assert.equal(byNo.get(501)?.hex, '0102030405060708')
  assert.equal(byNo.get(502)?.text, '默认计分组')
})

check('raw 排行榜默认记录：f1=1 / f4=默认排行榜 / f6=1', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const raw = readRoot25Raw(gil)
  const leaderboard = raw.sections.find((section) => section.field === 4)
  assert.ok(leaderboard?.fields[0]?.message)
  const record = leaderboard.fields[0].message!
  const byNo = new Map(record.map((field) => [field.number, field]))
  assert.equal(byNo.get(1)?.uint64, 1)
  assert.equal(byNo.get(4)?.text, '默认排行榜')
  assert.equal(byNo.get(6)?.uint64, 1)
})

check('raw: root25 缺失时 present=false 且不抛错', () => {
  const gil = buildSyntheticGil(undefined)
  const raw = readRoot25Raw(gil)
  assert.equal(raw.present, false)
  assert.equal(raw.sections.every((section) => !section.present && section.bytes === 0), true)
})

check('raw: root25 未知字段原样暴露', () => {
  const extra = new Uint8Array([
    ...emitWireMessage([textField(9, 'keep-me')]),
    ...emitWireMessage([varintField(11, 7)])
  ])
  const payload = new Uint8Array([
    ...hexToBytes(DEFAULT_ROOT25_HEX),
    ...emitWireMessage([messageField(9, extra)])
  ])
  const gil = buildSyntheticGil(payload)
  const raw = readRoot25Raw(gil)
  assert.equal(raw.unknownFields.length, 1)
  assert.equal(raw.unknownFields[0].number, 9)
})

// ───────────────────────── 2. JSON 安全（曾经崩） ─────────────────────────

check('JSON: achievementTableJson + prettyStableJson 不再崩溃', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const table = readAchievements(gil)
  const json = achievementTableJson(table)
  const text = prettyStableJson({ schemaVersion: 1, table: json })
  const parsed = JSON.parse(text) as { table: { normal: Array<Record<string, unknown>> } }
  assert.equal(parsed.table.normal.length, 1)
  assert.equal('undefined' in parsed.table.normal[0], false)
  assert.equal(text.length < 2000, true, `JSON must stay small, got ${text.length}B`)
})

check('JSON: 极致成就图标只输出 imageBytes，不铺 Uint8Array 键', () => {
  const fakeImage = new Uint8Array(32)
  for (let i = 0; i < fakeImage.length; i++) fakeImage[i] = (i * 7) & 0xff
  const group = new Uint8Array([
    ...emitWireMessage([
      varintField(2, 1),
      textField(3, '极致'),
      messageField(4, emitWireMessage([varintField(1, 2), textField(2, '普通')])),
      messageField(501, encodeExtremeImage(fakeImage))
    ])
  ])
  const gil = buildSyntheticGil(emitWireMessage([messageField(3, group)]))
  const table = readAchievements(gil)
  assert.equal(table.extreme.imageBytes, 32)
  const json = achievementTableJson(table)
  assert.equal(json.extreme.imageBytes, 32)
  const text = prettyStableJson(json)
  assert.equal(text.includes('"0":'), false, 'raw image bytes must not leak as object keys')
  assert.equal(text.length < 1000, true)
})

// ───────────────────────── 3. 写回 + 未知字段保留 ─────────────────────────

check('write: 往返一致且只替换 f3', () => {
  const source = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const result = writeAchievements(source, sampleTable())
  assert.equal(result.previousCount, 1)
  const read = readAchievements(result.bytes)
  assert.equal(read.extreme.name, '提瓦特之巅')
  assert.equal(read.normal.length, 3)
  assert.deepEqual(
    read.normal.map((entry) => [entry.id, entry.name, entry.count, entry.rarity, entry.hidden]),
    [
      [2, '初来乍到', 1, 'bronze', undefined],
      [3, '积少成多', 10, 'bronze', undefined],
      [4, '四行归元', 1, 'silver', true]
    ]
  )
  assert.deepEqual(read.flags, { f5: 1, f6: 1 })
  const before = root25PayloadOf(source)!
  const after = root25PayloadOf(result.bytes)!
  assert.notDeepEqual(Buffer.from(before).toString('hex'), Buffer.from(after).toString('hex'))
})

check('write: 计分组 f2 / 排行榜 f4 逐字节保留', () => {
  const source = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const result = writeAchievements(source, sampleTable())
  assert.equal(hexOf(sectionPayload(result.bytes, 2)), hexOf(sectionPayload(source, 2)))
  assert.equal(hexOf(sectionPayload(result.bytes, 4)), hexOf(sectionPayload(source, 4)))
})

check('write: root25 未知字段（f9）原样保留', () => {
  const base = hexToBytes(DEFAULT_ROOT25_HEX)
  const extra = emitWireMessage([textField(9, 'keep-me'), varintField(11, 7)])
  const payload = new Uint8Array([...base, ...emitWireMessage([messageField(9, extra)])])
  const source = buildSyntheticGil(payload)
  const result = writeAchievements(source, sampleTable())
  const kept = (parseWireMessage(root25PayloadOf(result.bytes)!) ?? []).find(
    (field) => field.number === 9 && field.wire === 2
  )
  assert.ok(kept, 'unknown root25 field f9 must survive')
  assert.equal(
    Buffer.from(kept.value as Uint8Array).toString('hex'),
    Buffer.from(extra).toString('hex')
  )
})

check('write: 成就组未知字段 f9 与默认条目未知字段 f3 保留', () => {
  const group = new Uint8Array([
    ...emitWireMessage([
      varintField(2, 1),
      textField(3, '极致'),
      // 编辑器默认条目带 f3=1（未编辑过的默认成就私有位），写回不能丢
      messageField(4, emitWireMessage([varintField(1, 2), textField(2, '默认成就'), varintField(3, 1), varintField(6, 10)])),
      messageField(9, emitWireMessage([varintField(1, 5)]))
    ])
  ])
  const source = buildSyntheticGil(emitWireMessage([messageField(3, group)]))
  const table: AchievementTable = {
    extreme: { id: 1, name: '极致' },
    normal: [{ id: 2, name: '默认成就', count: 10 }],
    flags: {}
  }
  const result = writeAchievements(source, table)
  const groupFields = parseWireMessage(sectionPayload(result.bytes, 3)!) ?? []
  const extraGroup = groupFields.find((field) => field.number === 9 && field.wire === 2)
  assert.ok(extraGroup, 'unknown group field f9 must survive')
  const entry = groupFields.find((field) => field.number === 4 && field.wire === 2)
  assert.ok(entry)
  const entryFields = parseWireMessage(entry.value as Uint8Array) ?? []
  assert.equal(
    entryFields.find((field) => field.number === 3 && field.wire === 0)?.value,
    1,
    'unknown entry field f3 must be preserved for the same 序号'
  )
})

check('write: 极致成就图标未在 spec 提供时保留地图现值', () => {
  const fakeImage = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 6])
  const group = emitWireMessage([
    varintField(2, 1),
    textField(3, '极致'),
    messageField(501, encodeExtremeImage(fakeImage))
  ])
  const source = buildSyntheticGil(emitWireMessage([messageField(3, new Uint8Array(group))]))
  const result = writeAchievements(source, {
    extreme: { id: 1, name: '极致' },
    normal: [],
    flags: {}
  })
  assert.equal(readAchievements(result.bytes).extreme.imageBytes, fakeImage.length)
})

check('write: 幂等（同一 spec 写两次字节一致，不膨胀）', () => {
  const source = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  const table = sampleTable()
  const once = writeAchievements(source, table)
  const twice = writeAchievements(once.bytes, table)
  assert.equal(
    Buffer.from(twice.bytes).toString('hex'),
    Buffer.from(once.bytes).toString('hex'),
    're-applying the same spec must be byte-identical'
  )
  assert.equal(readAchievements(twice.bytes).normal.length, 3)
})

// ───────────────────────── 4. 负例 ─────────────────────────

check('negative: 序号 <2 被拒', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '极致' },
        normal: [{ id: 1, name: '非法' }],
        flags: {}
      }),
    'must be an integer >= 2'
  )
})

check('negative: 重复序号被拒', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '极致' },
        normal: [
          { id: 3, name: 'A' },
          { id: 3, name: 'B' }
        ],
        flags: {}
      }),
    'duplicated achievement id 3'
  )
})

check('negative: 与极致成就撞号被拒', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 2, name: '极致' },
        normal: [{ id: 2, name: '撞号' }],
        flags: {}
      }),
    'collides with the extreme achievement'
  )
})

check('negative: 空名 / 计数 <1 / 极致成就空名被拒', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '   ' },
        normal: [],
        flags: {}
      }),
    'extreme achievement name is required'
  )
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '极致' },
        normal: [{ id: 3, name: '   ' }],
        flags: {}
      }),
    'has empty name'
  )
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '极致' },
        normal: [{ id: 3, name: 'A', count: 0 }],
        flags: {}
      }),
    'count must be an integer in 1..2147483647'
  )
})

check('negative: 无 root25 容器 fail-closed（read + write）', () => {
  const gil = buildSyntheticGil(undefined)
  expectThrow(() => readAchievements(gil), 'root 25 (achievement container) not found')
  expectThrow(() => writeAchievements(gil, sampleTable()), 'root 25 (achievement container) not found')
})

check('negative: root25 无成就组 f3 fail-closed', () => {
  const gil = buildSyntheticGil(emitWireMessage([messageField(2, hexToBytes('aa1f00'))]))
  expectThrow(() => readAchievements(gil), 'achievement group (root25.f3) not found')
  expectThrow(() => writeAchievements(gil, sampleTable()), 'achievement group (root25.f3) not found')
})

check('negative: 坏 payload fail-closed', () => {
  const bad = buildFile(new Uint8Array([0xff, 0x00, 0x01]), GSTS_HEADER)
  expectThrow(() => readAchievements(bad), 'malformed GIL payload')
})

check('negative: 序号上限（int32）被拒', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '极致' },
        normal: [{ id: 2147483648, name: '超界' }],
        flags: {}
      }),
    'must be <= 2147483647'
  )
})

check('negative: count 越界（1e20）被拒，不静默截断成 uint32', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '极致' },
        normal: [{ id: 2, name: 'A', count: 1e20 }],
        flags: {}
      }),
    'count must be an integer in 1..2147483647'
  )
  // 上限本身可用
  const ok = writeAchievements(gil, {
    extreme: { id: 1, name: '极致' },
    normal: [{ id: 2, name: 'A', count: 2147483647 }],
    flags: {}
  })
  assert.equal(readAchievements(ok.bytes).normal[0].count, 2147483647)
})

check('negative: 开关位非 0/1 被拒', () => {
  const gil = buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX))
  expectThrow(
    () =>
      writeAchievements(gil, {
        extreme: { id: 1, name: '极致' },
        normal: [],
        flags: { f5: 2 }
      }),
    'flags.f5 must be 0 or 1'
  )
})

check('negative: CLI 的 count=1e20 spec 被拒且源文件不变', () => {
  const fake = makeFakeSave()
  const specPath = path.join(fake.root, 'huge-count.json')
  fs.writeFileSync(
    specPath,
    JSON.stringify({ extreme: { id: 1, name: '极致' }, normal: [{ id: 2, name: 'A', count: 1e20 }] })
  )
  let status = 0
  let stderr = ''
  try {
    execFileSync(
      process.execPath,
      [TSX, GSTS, 'assets:achievements', 'apply', '--spec', specPath, '--map-id', String(MAP_ID), '--write'],
      { cwd: REPO, encoding: 'utf8', env: fake.env, stdio: ['ignore', 'pipe', 'pipe'] }
    )
  } catch (error) {
    const e = error as { status?: number; stderr?: string }
    status = e.status ?? 1
    stderr = e.stderr ?? ''
  }
  assert.equal(status, 1)
  assert.ok(
    stderr.includes('count must be a safe integer') ||
      stderr.includes('count must be an integer in 1..2147483647'),
    `got stderr: ${stderr}`
  )
  const verify = readAchievements(new Uint8Array(fs.readFileSync(fake.gilPath)))
  assert.equal(verify.normal[0].name, '默认成就', 'source map must not be written')
  assert.equal(verify.normal[0].count, 10)
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('negative: spec 未知键 fail-closed（不能静默忽略拼错的键）', () => {
  const fake = makeFakeSave()
  const specPath = path.join(fake.root, 'unknown-key.json')
  fs.writeFileSync(
    specPath,
    JSON.stringify({ extreme: { id: 1, name: '极致' }, normal: [{ id: 2, name: 'A', rarityy: 'gold' }] })
  )
  let status = 0
  let stderr = ''
  try {
    execFileSync(
      process.execPath,
      [TSX, GSTS, 'assets:achievements', 'apply', '--spec', specPath, '--map-id', String(MAP_ID)],
      { cwd: REPO, encoding: 'utf8', env: fake.env, stdio: ['ignore', 'pipe', 'pipe'] }
    )
  } catch (error) {
    const e = error as { status?: number; stderr?: string }
    status = e.status ?? 1
    stderr = e.stderr ?? ''
  }
  assert.equal(status, 1)
  assert.ok(stderr.includes('unknown spec.normal[0] key'), `got stderr: ${stderr}`)
  assert.ok(stderr.includes('rarityy'), `got stderr: ${stderr}`)
  // 坏 spec 不许改坏地图
  const verify = readAchievements(new Uint8Array(fs.readFileSync(fake.gilPath)))
  assert.equal(verify.normal[0].name, '默认成就')
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('negative: spec 顶层未知键 / 非 JSON 都 fail-closed', () => {
  const fake = makeFakeSave()
  const badTop = path.join(fake.root, 'bad-top.json')
  fs.writeFileSync(badTop, JSON.stringify({ extreme: { id: 1, name: '极致' }, normals: [] }))
  let status = 0
  let stderr = ''
  try {
    execFileSync(
      process.execPath,
      [TSX, GSTS, 'assets:achievements', 'apply', '--spec', badTop, '--map-id', String(MAP_ID)],
      { cwd: REPO, encoding: 'utf8', env: fake.env, stdio: ['ignore', 'pipe', 'pipe'] }
    )
  } catch (error) {
    const e = error as { status?: number; stderr?: string }
    status = e.status ?? 1
    stderr = e.stderr ?? ''
  }
  assert.equal(status, 1)
  assert.ok(stderr.includes('unknown spec key'), `got stderr: ${stderr}`)
  const notJson = path.join(fake.root, 'not-json.json')
  fs.writeFileSync(notJson, '{ extreme: ')
  let status2 = 0
  let stderr2 = ''
  try {
    execFileSync(
      process.execPath,
      [TSX, GSTS, 'assets:achievements', 'apply', '--spec', notJson, '--map-id', String(MAP_ID)],
      { cwd: REPO, encoding: 'utf8', env: fake.env, stdio: ['ignore', 'pipe', 'pipe'] }
    )
  } catch (error) {
    const e = error as { status?: number; stderr?: string }
    status2 = e.status ?? 1
    stderr2 = e.stderr ?? ''
  }
  assert.equal(status2, 1)
  assert.ok(stderr2.includes('spec is not valid JSON'), `got stderr: ${stderr2}`)
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('rarity 别名：耀金/星银/辉铜 与 gold/silver/bronze 等价，未知值报错', () => {
  assert.equal(normalizeRarity('耀金'), 'gold')
  assert.equal(normalizeRarity('星银'), 'silver')
  assert.equal(normalizeRarity('辉铜'), 'bronze')
  assert.equal(normalizeRarity('SILVER'), 'silver')
  expectThrow(() => normalizeRarity('钻石'), 'unknown achievement rarity')
})

// ───────────────────────── 5. CLI 端到端（合成存档目录） ─────────────────────────

/**
 * 合成存档布局：<tmp>/LocalLow/miHoYo/原神/BeyondLocal/<player>/...
 * 注意 **不能** 用 GSTS_BEYOND_LOCAL_ROOT——它同时作用 China/Global 两个 region，
 * detectGameRegion 会认为两份都在而返回 null（resolveBase 报 gameRegion is required）。
 * 用 GSTS_LOCALLOW_DIR 造单区目录才走得到 China。
 */
function makeFakeSave(): { root: string; env: NodeJS.ProcessEnv; gilPath: string; tempPath: string } {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gsts-achievements-test-'))
  const localLow = path.join(root, 'LocalLow')
  const beyond = path.join(localLow, 'miHoYo', '原神', 'BeyondLocal')
  const saveDir = path.join(beyond, String(PLAYER_ID), 'Beyond_Local_Save_Level', String(MAP_ID))
  const tempDir = path.join(beyond, String(PLAYER_ID), 'Temp')
  fs.mkdirSync(saveDir, { recursive: true })
  fs.mkdirSync(tempDir, { recursive: true })
  const gilPath = path.join(saveDir, MAP_ID + '.gil')
  const tempPath = path.join(tempDir, MAP_ID + '.gil')
  fs.writeFileSync(gilPath, buildSyntheticGil(hexToBytes(DEFAULT_ROOT25_HEX)))
  const env: NodeJS.ProcessEnv = { ...process.env, GSTS_LOCALLOW_DIR: localLow }
  delete env.GSTS_BEYOND_LOCAL_ROOT
  return { root, env, gilPath, tempPath }
}

function runCli(env: NodeJS.ProcessEnv, args: string[]): string {
  return execFileSync(process.execPath, [TSX, GSTS, ...args], {
    cwd: REPO,
    encoding: 'utf8',
    env,
    stdio: ['ignore', 'pipe', 'pipe']
  })
}

check('CLI: list --format json 不再崩且带计分组/排行榜摘要', () => {
  const fake = makeFakeSave()
  const env = fake.env
  const out = runCli(env, ['assets:achievements', 'list', '--map-id', String(MAP_ID), '--format', 'json'])
  const json = JSON.parse(out.slice(out.indexOf('{'))) as {
    kind: string
    table: { normal: Array<{ id: number; name: string }> }
    outer: { sections: Array<{ field: number; present: boolean; bytes: number }> }
  }
  assert.equal(json.kind, 'achievements-list')
  assert.equal(json.table.normal[0].name, '默认成就')
  const scoring = json.outer.sections.find((section) => section.field === 2)
  assert.equal(scoring?.bytes, 58)
  const leaderboard = json.outer.sections.find((section) => section.field === 4)
  assert.equal(leaderboard?.bytes, 23)
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('CLI: raw --format json 输出精确 int64 默认分值', () => {
  const fake = makeFakeSave()
  const env = fake.env
  const out = runCli(env, ['assets:achievements', 'raw', '--map-id', String(MAP_ID), '--format', 'json'])
  const json = JSON.parse(out.slice(out.indexOf('{'))) as {
    root25: { sections: Array<{ field: number; fields: Array<{ message?: Array<{ number: number; int64?: number }> }> }> }
  }
  const scoring = json.root25.sections.find((section) => section.field === 2)!
  const record = scoring.fields[0].message!
  const byNo = new Map(record.map((field) => [field.number, field]))
  assert.equal(byNo.get(3)?.int64, -5)
  assert.equal(byNo.get(5)?.int64, -20)
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('CLI: apply --write 备份 + Temp 同步 + 回读', () => {
  const fake = makeFakeSave()
  const env = fake.env
  const specPath = path.join(fake.root, 'spec.json')
  fs.writeFileSync(
    specPath,
    JSON.stringify({
      extreme: { id: 1, name: '提瓦特之巅' },
      normal: [
        { id: 2, name: '初来乍到', desc: '第一次开始一局游戏。', count: 1, rarity: 'bronze' },
        { id: 3, name: '积少成多', desc: '累计消掉 10 行方块。', count: 10, rarity: 'bronze' }
      ]
    })
  )
  const out = runCli(env, [
    'assets:achievements',
    'apply',
    '--spec',
    specPath,
    '--map-id',
    String(MAP_ID),
    '--write',
    '--format',
    'json'
  ])
  const json = JSON.parse(out.slice(out.indexOf('{'))) as {
    writePerformed: boolean
    temp?: string
    nextCount: number
    backup?: string
  }
  assert.equal(json.writePerformed, true)
  assert.equal(json.nextCount, 2)
  assert.ok(json.backup && fs.existsSync(json.backup), 'backup file must exist')
  assert.ok(json.temp && fs.existsSync(json.temp), 'Temp file must be synced')
  assert.equal(
    fs.readFileSync(json.temp!).toString('hex'),
    fs.readFileSync(fake.gilPath).toString('hex'),
    'Temp must match Save bytes'
  )
  const verify = readAchievements(new Uint8Array(fs.readFileSync(fake.gilPath)))
  assert.equal(verify.normal.length, 2)
  assert.equal(verify.extreme.name, '提瓦特之巅')
  // 计分组/排行榜没被写坏
  const raw = readRoot25Raw(new Uint8Array(fs.readFileSync(fake.gilPath)))
  assert.equal(raw.sections.find((section) => section.field === 2)?.bytes, 58)
  assert.equal(raw.sections.find((section) => section.field === 4)?.bytes, 23)
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('CLI: 预览模式（无 --write/--output）不动源文件', () => {
  const fake = makeFakeSave()
  const before = sha256File(fake.gilPath)
  const specPath = path.join(fake.root, 'preview.json')
  fs.writeFileSync(
    specPath,
    JSON.stringify({ extreme: { id: 1, name: '只预览' }, normal: [{ id: 2, name: 'A' }] })
  )
  const out = runCli(fake.env, [
    'assets:achievements',
    'apply',
    '--spec',
    specPath,
    '--map-id',
    String(MAP_ID)
  ])
  assert.ok(out.includes('preview only'), 'preview must say it did not write')
  assert.equal(sha256File(fake.gilPath), before, 'preview must not touch the source map')
  assert.equal(fs.readFileSync(fake.gilPath).length, fs.statSync(fake.gilPath).size)
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('CLI: 坏 spec 退出码 1 且 stderr 带 [error]', () => {
  const fake = makeFakeSave()
  const env = fake.env
  const specPath = path.join(fake.root, 'bad-spec.json')
  fs.writeFileSync(specPath, JSON.stringify({ extreme: { id: 1, name: '极致' }, normal: [{ id: 1, name: '非法序号' }] }))
  let status = 0
  let stderr = ''
  try {
    execFileSync(
      process.execPath,
      [TSX, GSTS, 'assets:achievements', 'apply', '--spec', specPath, '--map-id', String(MAP_ID)],
      { cwd: REPO, encoding: 'utf8', env, stdio: ['ignore', 'pipe', 'pipe'] }
    )
  } catch (error) {
    const e = error as { status?: number; stderr?: string }
    status = e.status ?? 1
    stderr = e.stderr ?? ''
  }
  assert.equal(status, 1)
  assert.ok(stderr.includes('[error]'), `stderr must carry [error], got: ${stderr}`)
  assert.ok(stderr.includes('>= 2'), 'stderr must explain the 序号 rule')
  fs.rmSync(fake.root, { recursive: true, force: true })
})

check('CLI: assets:giftboxes / assets:settlement not-supported（exit 1 + 明确错误码）', () => {
  const fake = makeFakeSave()
  for (const [command, code] of [
    ['assets:giftboxes', 'E_GIFTBOX_WIRE_UNPROVEN'],
    ['assets:settlement', 'E_SETTLEMENT_WIRE_UNPROVEN']
  ] as const) {
    let status = 0
    let stdout = ''
    try {
      execFileSync(process.execPath, [TSX, GSTS, command, '--format', 'json'], {
        cwd: REPO,
        encoding: 'utf8',
        env: fake.env,
        stdio: ['ignore', 'pipe', 'pipe']
      })
    } catch (error) {
      const e = error as { status?: number; stdout?: string }
      status = e.status ?? 1
      stdout = e.stdout ?? ''
    }
    assert.equal(status, 1, command + ' must exit 1')
    const report = JSON.parse(stdout.slice(stdout.indexOf('{'))) as {
      supported: boolean
      code: string
      evidence: string[]
      nextStep: string
    }
    assert.equal(report.supported, false)
    assert.equal(report.code, code)
    assert.ok(report.evidence.length >= 3, 'gap evidence must be listed')
    assert.ok(report.nextStep.includes('编辑器'), 'next step must tell the user what to configure')
  }
  fs.rmSync(fake.root, { recursive: true, force: true })
})

console.log('')
console.log(`SUMMARY pass=${PASSED.length} fail=${FAILED}`)
if (FAILED > 0) process.exitCode = 1
