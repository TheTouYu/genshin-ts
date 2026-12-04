#!/usr/bin/env node
/**
 * tools/qax-anim-set.mjs — 给客户端「界面动效 / 全屏界面动效」控件写动画资源 ID（只读输入 → 新文件输出，零依赖）
 *
 * 背景（task-3 存量证据闭合，2026-12-04）：
 *   客户端控件 root9 记录里，组件 f505 的 f502 类型码 98=界面动效、99=全屏界面动效。
 *   两条专属组件默认 37B，资源槽是空 message：
 *     界面动效     (98): f505[type=98].f503.f86 = 空  → 写 { f501: <界面动效资源ID> } 后组件 43B
 *     全屏界面动效 (99): f505[type=99].f503.f87 = 空  → 写 { f501: <界面动效资源ID> } 后组件 43B
 *   资源 ID 目录见 resources/ui_semantic_names.json tables.uiEffects（例如 10001001=雷能量满值1）。
 *   真实已配置样本：地图 1073741846 记录 1073742513/1073742514（43B 组件，f86.f501=10001001）。
 *   官方 API 元数据：ClientUIAnimationControl.field.animationId (int) / playSoundEffect (bool) / layer (enum)。
 *
 * 安全约束（硬）：
 *   - 只读 --input；只写 --output 新文件；--output 与 --input 不得相同。
 *   - 拒绝把 --output 写进真实游戏存档目录（路径含 BeyondLocal / Beyond_Local_Save_Level / LocalLow\\miHoYo）。
 *   - 输出前在内存里重新解析校验（不改盘上任何现存文件），校验不过不写。
 *
 * 用法：
 *   node tools/qax-anim-set.mjs --input <before.gil> --output <candidate.gil> [选项]
 *
 * 选项：
 *   --id <n>                界面动效资源 ID（默认 10001001 = 雷能量满值1）
 *   --animation-record <n>  界面动效记录 ID（默认 1073742512）
 *   --fsanim-record <n>     全屏界面动效记录 ID（默认 1073742513）
 *   --animation-only        只处理界面动效记录
 *   --fsanim-only           只处理全屏界面动效记录
 *   --force                 资源槽已非空时允许覆盖（默认 fail-closed）
 *   --overwrite             --output 已存在时允许覆盖
 *   --json                  输出 JSON
 *   -h, --help
 *
 * 退出码：0 成功（含幂等 no-op）；1 前置/校验失败（fail-closed，不写输出）；2 用法错误
 */

import { createHash } from 'node:crypto'
import { existsSync, mkdirSync, readFileSync, writeFileSync, statSync } from 'node:fs'
import path from 'node:path'
import process from 'node:process'
import { readGil, parseFields, topField } from './qax-diff.mjs'

const DEFAULT_RESOURCE_ID = 10001001 // 雷能量满值1
const DEFAULT_ANIMATION_RECORD = 1073742512
const DEFAULT_FSANIM_RECORD = 1073742513
const TYPE_ANIMATION = 98
const TYPE_FSANIM = 99
const SLOT_ANIMATION = 86
const SLOT_FSANIM = 87
const HEAD_TAG = 0x0326
const TAIL_TAG = 0x0679
const USAGE = [
  '用法: node tools/qax-anim-set.mjs --input <before.gil> --output <candidate.gil> [选项]',
  '',
  '选项:',
  '  --id <n>                界面动效资源 ID（默认 10001001 = 雷能量满值1）',
  '  --animation-record <n>  界面动效记录 ID（默认 1073742512）',
  '  --fsanim-record <n>     全屏界面动效记录 ID（默认 1073742513）',
  '  --animation-only        只处理界面动效记录',
  '  --fsanim-only           只处理全屏界面动效记录',
  '  --force                 资源槽已非空时允许覆盖（默认 fail-closed）',
  '  --overwrite             --output 已存在时允许覆盖',
  '  --json                  输出 JSON',
  '  -h, --help'
].join('\n')

function sha256(bytes) {
  return createHash('sha256').update(bytes).digest('hex')
}

// ---------------- wire 编码（与 qax-diff 的解析对称） ----------------
function encodeVarint(value) {
  if (!Number.isSafeInteger(value) || value < 0) throw new Error('varint 只支持非负安全整数: ' + value)
  const out = []
  let v = value
  while (v >= 0x80) {
    out.push((v % 128) | 0x80)
    v = Math.floor(v / 128)
  }
  out.push(v)
  return Uint8Array.from(out)
}

function emitField(f) {
  const key = encodeVarint(f.no * 8 + f.wire)
  if (f.wire === 0) return Buffer.concat([Buffer.from(key), Buffer.from(encodeVarint(f.value))])
  if (f.wire === 2) {
    const b = Buffer.from(f.value)
    return Buffer.concat([Buffer.from(key), Buffer.from(encodeVarint(b.length)), b])
  }
  if (f.wire === 1 || f.wire === 5) {
    const b = Buffer.from(f.value)
    if (b.length !== (f.wire === 1 ? 8 : 4)) throw new Error('fixed 字段长度不对: f' + f.no)
    return Buffer.concat([Buffer.from(key), b])
  }
  throw new Error('不支持的 wire 类型: ' + f.wire)
}

function emitFields(fields) {
  return new Uint8Array(Buffer.concat(fields.map(emitField)))
}

function fieldValueEqual(a, b) {
  if (a.wire !== b.wire) return false
  if (a.wire === 0) return a.value === b.value
  return Buffer.from(a.value).equals(Buffer.from(b.value))
}

function readU32(bytes, off) {
  return ((bytes[off] << 24) >>> 0) + (bytes[off + 1] << 16) + (bytes[off + 2] << 8) + bytes[off + 3]
}

function readGilBytes(bytes) {
  if (bytes.length < 24) throw new Error('文件太小: ' + bytes.length + 'B')
  const payload = bytes.subarray(20, bytes.length - 4)
  const top = parseFields(payload)
  if (!top) throw new Error('payload 不是可解析的 wire message')
  return { bytes, payload, top }
}

/** 用原文件 header 的 schema/fileType 重建 GIL：header 里两处长度字段必须同步更新 */
function buildGil(payload, sourceBytes) {
  const schema = readU32(sourceBytes, 4)
  const fileType = readU32(sourceBytes, 12)
  if (readU32(sourceBytes, 8) !== HEAD_TAG) throw new Error('输入 headTag 不是 0x0326')
  if (readU32(sourceBytes, sourceBytes.length - 4) !== TAIL_TAG) throw new Error('输入 tailTag 不是 0x0679')
  const oldPayloadLen = sourceBytes.length - 24
  if (readU32(sourceBytes, 0) !== oldPayloadLen + 20 || readU32(sourceBytes, 16) !== oldPayloadLen) {
    throw new Error('输入 header 长度字段自相矛盾，拒绝重建')
  }
  const out = Buffer.alloc(payload.length + 24)
  const view = new DataView(out.buffer, out.byteOffset, out.byteLength)
  view.setUint32(0, payload.length + 20, false)
  view.setUint32(4, schema, false)
  view.setUint32(8, HEAD_TAG, false)
  view.setUint32(12, fileType, false)
  view.setUint32(16, payload.length, false)
  Buffer.from(payload).copy(out, 20)
  view.setUint32(out.length - 4, TAIL_TAG, false)
  return new Uint8Array(out)
}

// ---------------- 记录定位与资源槽写入 ----------------
function recordIdOf(recordField) {
  const m = parseFields(recordField.value)
  if (!m) return undefined
  return m.find((f) => f.no === 501 && f.wire === 0)?.value
}

function componentTypeOf(componentField) {
  const sub = parseFields(componentField.value)
  if (!sub) return undefined
  return sub.find((f) => f.no === 502 && f.wire === 0)?.value
}

/** 在一条 root9 记录里把指定类型组件的资源槽写成 {f501: resourceId}（幂等） */
function patchRecord(recordBytes, typeCode, slotNo, resourceId, force) {
  const fields = parseFields(recordBytes)
  if (!fields) throw new Error('记录不是可解析 wire message')
  const compPositions = []
  fields.forEach(function (f, i) {
    if (f.no !== 505 || f.wire !== 2) return
    if (componentTypeOf(f) === typeCode) compPositions.push(i)
  })
  if (compPositions.length === 0) {
    const seen = fields.filter(function (f) { return f.no === 505 && f.wire === 2 }).map(componentTypeOf)
    throw new Error('记录里找不到组件 f502=' + typeCode + '；现有组件类型=[' + seen.join(',') + ']')
  }
  if (compPositions.length > 1) throw new Error('记录里组件 f502=' + typeCode + ' 出现 ' + compPositions.length + ' 次，拒绝猜哪个')
  const compPos = compPositions[0]
  const compFields = parseFields(fields[compPos].value)
  const cfgPos = compFields.findIndex(function (f) { return f.no === 503 && f.wire === 2 })
  if (cfgPos < 0) throw new Error('组件 f502=' + typeCode + ' 缺少配置块 f503')
  const cfgFields = parseFields(compFields[cfgPos].value)
  if (!cfgFields) throw new Error('组件 f502=' + typeCode + ' 的 f503 不是 message')
  const slotPos = cfgFields.findIndex(function (f) { return f.no === slotNo && f.wire === 2 })
  if (slotPos < 0) throw new Error('组件 f502=' + typeCode + ' 的 f503 里找不到资源槽 f' + slotNo)
  const slotFields = parseFields(cfgFields[slotPos].value)
  if (!slotFields) throw new Error('资源槽 f' + slotNo + ' 不是 message')
  const existing = slotFields.find(function (f) { return f.no === 501 && f.wire === 0 })?.value
  const alreadyExact = slotFields.length === 1 && existing === resourceId
  if (alreadyExact) {
    return { mode: 'noop', recordBytes, componentBytesBefore: fields[compPos].value.length, componentBytesAfter: fields[compPos].value.length, existing }
  }
  if (slotFields.length > 0 && !force) {
    const hint = existing === undefined ? '(无 f501)' : 'f501=' + existing
    throw new Error('资源槽 f' + slotNo + ' 已非空（' + slotFields.length + ' 个字段, ' + hint + '），fail-closed；确要覆盖请加 --force')
  }
  const newSlot = emitFields([{ no: 501, wire: 0, value: resourceId }])
  const newCfg = emitFields(cfgFields.map(function (f, i) { return i === slotPos ? { no: slotNo, wire: 2, value: newSlot } : f }))
  const newComp = emitFields(compFields.map(function (f, i) { return i === cfgPos ? { no: 503, wire: 2, value: newCfg } : f }))
  const newRecord = emitFields(fields.map(function (f, i) { return i === compPos ? { no: 505, wire: 2, value: newComp } : f }))
  return { mode: slotFields.length === 0 ? 'set' : 'force', recordBytes: newRecord, componentBytesBefore: fields[compPos].value.length, componentBytesAfter: newComp.length, existing }
}

/** 在输出字节里回读校验：组件 43B、槽里恰好 {f501:id}、记录 id/父字段保留、其他记录逐字节不变 */
function verifyCandidate(sourceBytes, candidateBytes, patches, ids) {
  const src = readGilBytes(sourceBytes)
  const out = readGilBytes(candidateBytes)
  if (readU32(candidateBytes, 0) !== out.payload.length + 20 || readU32(candidateBytes, 16) !== out.payload.length) {
    throw new Error('输出 header 长度字段不一致')
  }
  if (readU32(candidateBytes, 8) !== HEAD_TAG || readU32(candidateBytes, candidateBytes.length - 4) !== TAIL_TAG) {
    throw new Error('输出 header/tail tag 不对')
  }
  // 顶层字段逐项比：只允许 root 9 变化，且 root号/顺序/wire 不变
  if (src.top.length !== out.top.length) throw new Error('顶层 root 数量变化')
  let root9Changed = 0
  for (let i = 0; i < src.top.length; i++) {
    const a = src.top[i]
    const b = out.top[i]
    if (a.no !== b.no || a.wire !== b.wire) throw new Error('顶层 root 顺序/字段号变化 @' + i)
    if (a.no !== 9 && !fieldValueEqual(a, b)) throw new Error('非 root9 的顶层字段被改动: f' + a.no)
    if (a.no === 9) {
      if (a.wire !== 2 || b.wire !== 2) throw new Error('root9 不是 message')
      root9Changed++
    }
  }
  if (root9Changed !== 1) throw new Error('root9 数量不是 1')
  const srcSec = parseFields(topField(src, 9).value)
  const outSec = parseFields(topField(out, 9).value)
  const srcRecs = srcSec.filter(function (f) { return f.no === 502 && f.wire === 2 })
  const outRecs = outSec.filter(function (f) { return f.no === 502 && f.wire === 2 })
  if (srcRecs.length !== outRecs.length) throw new Error('root9 记录数变化: ' + srcRecs.length + ' -> ' + outRecs.length)
  const patchedIds = new Set(patches.filter(function (p) { return p.mode !== 'noop' }).map(function (p) { return p.recordId }))
  let checked = 0
  const readback = []
  for (let i = 0; i < srcRecs.length; i++) {
    const srcId = recordIdOf(srcRecs[i])
    const outId = recordIdOf(outRecs[i])
    if (srcId !== outId) throw new Error('root9 记录顺序/ID 变化 @' + i + ': ' + srcId + ' -> ' + outId)
    if (!patchedIds.has(srcId)) {
      if (!Buffer.from(srcRecs[i].value).equals(Buffer.from(outRecs[i].value))) throw new Error('未声明修改的记录 ' + srcId + ' 字节变了')
      continue
    }
    const spec = patches.find(function (p) { return p.recordId === srcId })
    checked++
    const outFields = parseFields(outRecs[i].value)
    const comp = outFields.find(function (f) { return f.no === 505 && f.wire === 2 && componentTypeOf(f) === spec.typeCode })
    if (!comp) throw new Error('回读失败: 记录 ' + srcId + ' 找不到 f502=' + spec.typeCode + ' 组件')
    if (comp.value.length !== 43) throw new Error('回读失败: 记录 ' + srcId + ' 组件 ' + spec.typeCode + ' 尺寸=' + comp.value.length + 'B，期望 43B')
    const compFields = parseFields(comp.value)
    const cfg = parseFields(compFields.find(function (f) { return f.no === 503 && f.wire === 2 }).value)
    const slot = parseFields(cfg.find(function (f) { return f.no === spec.slotNo && f.wire === 2 }).value)
    if (slot.length !== 1) throw new Error('回读失败: 记录 ' + srcId + ' 槽 f' + spec.slotNo + ' 字段数=' + slot.length + '，期望 1')
    if (slot[0].no !== 501 || slot[0].wire !== 0 || slot[0].value !== ids.resourceId) {
      throw new Error('回读失败: 记录 ' + srcId + ' 槽 f' + spec.slotNo + ' 内容不是 {f501:' + ids.resourceId + '}')
    }
    // 父字段 f504 与记录自身 id 未被破坏
    if (outFields.find(function (f) { return f.no === 501 && f.wire === 0 })?.value !== srcId) throw new Error('回读失败: 记录 ' + srcId + ' 的 f501 变了')
    readback.push({ recordId: srcId, typeCode: spec.typeCode, slotNo: spec.slotNo, componentBytes: comp.value.length, value: slot[0].value })
  }
  if (checked !== patchedIds.size) throw new Error('回读记录数不符: ' + checked + ' / ' + patchedIds.size)
  return readback
}

// ---------------- 主流程 ----------------
function parseArgs(argv) {
  const opts = {
    input: undefined,
    output: undefined,
    resourceId: DEFAULT_RESOURCE_ID,
    animationRecord: DEFAULT_ANIMATION_RECORD,
    fsanimRecord: DEFAULT_FSANIM_RECORD,
    animationOnly: false,
    fsanimOnly: false,
    force: false,
    overwrite: false,
    json: false
  }
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === '-h' || a === '--help') {
      console.log(USAGE)
      process.exit(0)
    } else if (a === '--input') opts.input = argv[++i]
    else if (a === '--output') opts.output = argv[++i]
    else if (a === '--id') opts.resourceId = Number(argv[++i])
    else if (a === '--animation-record') opts.animationRecord = Number(argv[++i])
    else if (a === '--fsanim-record') opts.fsanimRecord = Number(argv[++i])
    else if (a === '--animation-only') opts.animationOnly = true
    else if (a === '--fsanim-only') opts.fsanimOnly = true
    else if (a === '--force') opts.force = true
    else if (a === '--overwrite') opts.overwrite = true
    else if (a === '--json') opts.json = true
    else {
      console.error('[qax-anim-set] 未知参数: ' + a)
      console.error(USAGE)
      process.exit(2)
    }
  }
  return opts
}

function isRealSavePath(p) {
  const norm = p.replace(/\\/g, '/').toLowerCase()
  return norm.includes('beyondlocal') || norm.includes('beyond_local_save_level') || norm.includes('locallow/mihoyo') || norm.includes('/原神/beyond')
}

function main() {
  const opts = parseArgs(process.argv.slice(2))
  if (!opts.input || !opts.output) {
    console.error('[qax-anim-set] 需要 --input 与 --output')
    console.error(USAGE)
    process.exit(2)
  }
  if (!Number.isSafeInteger(opts.resourceId) || opts.resourceId <= 0) {
    console.error('[qax-anim-set] --id 必须是正整数')
    process.exit(2)
  }
  const inputPath = path.resolve(opts.input)
  const outputPath = path.resolve(opts.output)
  if (inputPath === outputPath) {
    console.error('[qax-anim-set] --output 不能与 --input 相同（本工具绝不原地写）')
    process.exit(1)
  }
  if (isRealSavePath(outputPath)) {
    console.error('[qax-anim-set] 拒绝写入游戏真实存档目录: ' + outputPath)
    process.exit(1)
  }
  if (!existsSync(inputPath) || !statSync(inputPath).isFile()) {
    console.error('[qax-anim-set] 输入不存在或不是文件: ' + inputPath)
    process.exit(1)
  }
  if (existsSync(outputPath) && !opts.overwrite) {
    console.error('[qax-anim-set] 输出已存在且未加 --overwrite: ' + outputPath)
    process.exit(1)
  }
  if (opts.animationOnly && opts.fsanimOnly) {
    console.error('[qax-anim-set] --animation-only 与 --fsanim-only 不能同时用')
    process.exit(2)
  }

  const sourceBytes = new Uint8Array(readFileSync(inputPath))
  let gil
  try {
    gil = readGil(inputPath)
  } catch (e) {
    console.error('[qax-anim-set] 输入不是可解析 .gil: ' + e.message)
    process.exit(1)
  }
  const r9Field = topField(gil, 9)
  if (!r9Field || r9Field.wire !== 2) {
    console.error('[qax-anim-set] 输入 .gil 没有可解析的 root9')
    process.exit(1)
  }
  const sectionFields = parseFields(r9Field.value)
  if (!sectionFields) {
    console.error('[qax-anim-set] root9 不是 message')
    process.exit(1)
  }

  const targets = []
  if (!opts.fsanimOnly) targets.push({ recordId: opts.animationRecord, typeCode: TYPE_ANIMATION, slotNo: SLOT_ANIMATION, label: '界面动效' })
  if (!opts.animationOnly) targets.push({ recordId: opts.fsanimRecord, typeCode: TYPE_FSANIM, slotNo: SLOT_FSANIM, label: '全屏界面动效' })

  const patches = []
  const newSection = sectionFields.slice()
  for (const target of targets) {
    const recPos = sectionFields.findIndex(function (f) { return f.no === 502 && f.wire === 2 && recordIdOf(f) === target.recordId })
    if (recPos < 0) {
      console.error('[qax-anim-set] root9 里找不到记录 ' + target.recordId + '（' + target.label + '）')
      process.exit(1)
    }
    let result
    try {
      result = patchRecord(sectionFields[recPos].value, target.typeCode, target.slotNo, opts.resourceId, opts.force)
    } catch (e) {
      console.error('[qax-anim-set] 记录 ' + target.recordId + '（' + target.label + '）失败: ' + e.message)
      process.exit(1)
    }
    patches.push({
      recordId: target.recordId,
      label: target.label,
      typeCode: target.typeCode,
      slotNo: target.slotNo,
      mode: result.mode,
      componentBytesBefore: result.componentBytesBefore,
      componentBytesAfter: result.componentBytesAfter,
      existing: result.existing
    })
    if (result.recordBytes !== sectionFields[recPos].value) {
      newSection[recPos] = { no: 502, wire: 2, value: result.recordBytes }
    }
  }

  const changed = patches.filter(function (p) { return p.mode !== 'noop' })
  let candidateBytes
  if (changed.length === 0) {
    candidateBytes = sourceBytes
  } else {
    const newPayload = emitFields(gil.top.map(function (f) { return f.no === 9 ? { no: 9, wire: 2, value: emitFields(newSection) } : f }))
    candidateBytes = buildGil(newPayload, sourceBytes)
    const expectedDelta = changed.reduce(function (sum, p) { return sum + (p.componentBytesAfter - p.componentBytesBefore) }, 0)
    if (candidateBytes.length !== sourceBytes.length + expectedDelta) {
      console.error('[qax-anim-set] 输出长度 ' + candidateBytes.length + 'B，期望 ' + (sourceBytes.length + expectedDelta) + 'B（+' + expectedDelta + '），fail-closed')
      process.exit(1)
    }
  }

  // 输出前内存重解析校验（不写盘）
  let readback = []
  try {
    readback = verifyCandidate(sourceBytes, candidateBytes, patches, { resourceId: opts.resourceId })
  } catch (e) {
    console.error('[qax-anim-set] 输出前校验失败: ' + e.message)
    process.exit(1)
  }

  mkdirSync(path.dirname(outputPath), { recursive: true })
  writeFileSync(outputPath, candidateBytes)

  // 写盘后再从磁盘回读一次（防写入截断）
  const persisted = new Uint8Array(readFileSync(outputPath))
  try {
    verifyCandidate(sourceBytes, persisted, patches, { resourceId: opts.resourceId })
  } catch (e) {
    console.error('[qax-anim-set] 落盘后回读校验失败（文件已写，请勿使用）: ' + e.message)
    process.exit(1)
  }

  const result = {
    ok: true,
    noop: changed.length === 0,
    resourceId: opts.resourceId,
    input: { path: inputPath, size: sourceBytes.length, sha256: sha256(sourceBytes) },
    output: { path: outputPath, size: persisted.length, sha256: sha256(persisted) },
    deltaBytes: persisted.length - sourceBytes.length,
    patches,
    readback
  }
  if (opts.json) {
    console.log(JSON.stringify(result, null, 2))
  } else {
    console.log('== qax-anim-set ==')
    console.log('input : ' + inputPath + '  size=' + sourceBytes.length + ' sha256=' + result.input.sha256)
    console.log('output: ' + outputPath + '  size=' + persisted.length + ' sha256=' + result.output.sha256)
    console.log('delta : ' + result.deltaBytes + 'B' + (result.noop ? '  (no-op: 已是目标值，输出=输入副本)' : ''))
    for (const p of patches) {
      console.log('  record ' + p.recordId + ' (' + p.label + ' f502=' + p.typeCode + ') mode=' + p.mode + ' 组件 ' + p.componentBytesBefore + 'B -> ' + p.componentBytesAfter + 'B')
    }
    for (const r of readback) {
      console.log('  readback: record ' + r.recordId + ' f502=' + r.typeCode + ' 槽 f' + r.slotNo + ' -> {f501:' + r.value + '} 组件 ' + r.componentBytes + 'B')
    }
    console.log('verify: OK（root9 记录数不变、非目标记录逐字节不变、header 长度字段已同步）')
  }
  process.exit(0)
}

main()
