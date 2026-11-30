#!/usr/bin/env node
// 技能体积预算：防止「每次复盘都往技能里加一段」把技能越堆越长。
//
// 规则（与 task-retrospective / skill-creator 的口径一致）：
//   - SKILL.md 目标 ≤ 10KB / ≤ 150 行（skill-creator 既有硬门）
//   - 单个 references/*.md ≤ 24KB
//   - 技能内 .md 总量只减不增：相对基线允许 +1KB（纠错/补文件名），超过即 FAIL
//   - 超目标的存量不追溯（baseline 记录现状），但基线只能通过「净减」重新校准
//
// 用法：
//   node scripts/skills-budget.mjs                 # 体检（默认 check）
//   node scripts/skills-budget.mjs --json          # 机器可读
//   node scripts/skills-budget.mjs --dups          # 额外报告跨技能重复段落
//   node scripts/skills-budget.mjs --update        # 把当前体积写成新基线（净增则拒绝）
//   node scripts/skills-budget.mjs --strict        # 超目标也算失败（CI 用）
//   node scripts/skills-budget.mjs --skill <名>    # 只看一个技能
//
// 退出码：0 通过；1 有增长/超限（--strict）；2 用法或基线缺失。

import fs from 'node:fs'
import path from 'node:path'
import { createHash } from 'node:crypto'
import { fileURLToPath } from 'node:url'

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const SKILLS = path.join(ROOT, '.agents', 'skills')
const BASELINE = path.join(SKILLS, 'budget-baseline.json')

const LIMITS = {
  entryBytes: 10 * 1024,
  entryLines: 150,
  refBytes: 24 * 1024,
  growthBytes: 1024,
}

const args = process.argv.slice(2)
const opt = {
  json: args.includes('--json'),
  dups: args.includes('--dups'),
  strict: args.includes('--strict'),
  update: args.includes('--update'),
  skill: valueOf('--skill'),
  quiet: args.includes('--quiet'),
}

function valueOf(flag) {
  const i = args.indexOf(flag)
  return i >= 0 ? args[i + 1] : undefined
}

function walk(dir) {
  const out = []
  if (!fs.existsSync(dir)) return out
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name)
    if (e.isDirectory()) out.push(...walk(p))
    else if (e.isFile() && e.name.endsWith('.md')) out.push(p)
  }
  return out
}

function measure() {
  const skills = {}
  for (const e of fs.readdirSync(SKILLS, { withFileTypes: true })) {
    if (!e.isDirectory()) continue
    const dir = path.join(SKILLS, e.name)
    const entry = path.join(dir, 'SKILL.md')
    if (!fs.existsSync(entry)) continue
    const files = walk(dir)
    let mdBytes = 0
    const fileMap = {}
    for (const f of files) {
      const rel = path.relative(dir, f).replace(/\\/g, '/')
      const buf = fs.readFileSync(f)
      const n = buf.length
      fileMap[rel] = n
      mdBytes += n
    }
    const eb = fileMap['SKILL.md'] || 0
    const el = fs.readFileSync(entry, 'utf8').split('\n').length
    skills[e.name] = { entryBytes: eb, entryLines: el, mdBytes, files: fileMap }
  }
  return skills
}

function loadBaseline() {
  if (!fs.existsSync(BASELINE)) return null
  try {
    return JSON.parse(fs.readFileSync(BASELINE, 'utf8'))
  } catch (err) {
    console.error(`基线无法解析：${BASELINE} :: ${err.message}`)
    process.exit(2)
  }
}

function fmt(n) {
  return n >= 1024 ? `${(n / 1024).toFixed(1)}K` : `${n}B`
}

function diffTable(now, base) {
  const rows = []
  for (const name of Object.keys(now)) {
    const n = now[name]
    const b = base.skills?.[name]
    const delta = b ? n.mdBytes - b.mdBytes : 0
    const entryDelta = b ? n.entryBytes - b.entryBytes : 0
    const maxRef = Object.entries(n.files)
      .filter(([f]) => f !== 'SKILL.md')
      .sort((a, b2) => b2[1] - a[1])[0]
    const over = []
    if (n.entryBytes > LIMITS.entryBytes) over.push(`entry ${fmt(n.entryBytes)}>10K`)
    if (n.entryLines > LIMITS.entryLines) over.push(`entry ${n.entryLines}行>150`)
    if (maxRef && maxRef[1] > LIMITS.refBytes) over.push(`ref ${fmt(maxRef[1])}>24K`)
    rows.push({
      name,
      entryBytes: n.entryBytes,
      entryLines: n.entryLines,
      mdBytes: n.mdBytes,
      files: Object.keys(n.files).length,
      delta,
      entryDelta,
      new: !b,
      maxRef: maxRef ? { file: maxRef[0], bytes: maxRef[1] } : null,
      over,
    })
  }
  rows.sort((a, b) => b.delta - a.delta || b.mdBytes - a.mdBytes)
  return rows
}

function duplicateBlocks(now) {
  const seen = new Map()
  const hits = []
  for (const [skill, m] of Object.entries(now)) {
    for (const [rel, bytes] of Object.entries(m.files)) {
      if (bytes < 300) continue
      const text = fs.readFileSync(path.join(SKILLS, skill, rel), 'utf8')
      for (const raw of text.split(/\n\s*\n/)) {
        const para = raw.replace(/\s+/g, ' ').trim()
        if (para.length < 300) continue
        const h = createHash('sha1').update(para).digest('hex')
        const prev = seen.get(h)
        if (prev && prev.skill !== skill) {
          hits.push({ a: `${prev.skill}/${prev.file}`, b: `${skill}/${rel}`, chars: para.length, head: para.slice(0, 80) })
        } else if (!prev) {
          seen.set(h, { skill, file: rel })
        }
      }
    }
  }
  return hits
}

const now = measure()
const base = loadBaseline()
const only = opt.skill ? { [opt.skill]: now[opt.skill] } : now
if (opt.skill && !now[opt.skill]) {
  console.error(`没有这个技能：${opt.skill}`)
  process.exit(2)
}

if (opt.update) {
  if (!base) {
    console.error(`基线不存在：${BASELINE}（首次请用 --init）`)
    process.exit(2)
  }
  const grown = diffTable(only, base).filter((r) => r.delta > LIMITS.growthBytes || r.entryDelta > LIMITS.growthBytes)
  if (grown.length && !args.includes('--force')) {
    console.error('拒绝写入基线：以下技能相对基线在增长（先合并/删除，或明确用 --force）：')
    for (const r of grown) console.error(`  ${r.name}  total ${r.delta >= 0 ? '+' : ''}${fmt(r.delta)}  entry ${r.entryDelta >= 0 ? '+' : ''}${fmt(r.entryDelta)}`)
    process.exit(1)
  }
  const next = {
    generatedAt: new Date().toISOString().slice(0, 19),
    limits: LIMITS,
    skills: Object.fromEntries(Object.entries(now).map(([k, v]) => [k, { entryBytes: v.entryBytes, entryLines: v.entryLines, mdBytes: v.mdBytes, files: v.files }])),
  }
  fs.writeFileSync(BASELINE, `${JSON.stringify(next, null, 2)}\n`, 'utf8')
  console.log(`基线已更新：${path.relative(ROOT, BASELINE)}（${Object.keys(next.skills).length} 个技能）`)
  process.exit(0)
}

if (args.includes('--init')) {
  const next = {
    generatedAt: new Date().toISOString().slice(0, 19),
    limits: LIMITS,
    skills: Object.fromEntries(Object.entries(now).map(([k, v]) => [k, { entryBytes: v.entryBytes, entryLines: v.entryLines, mdBytes: v.mdBytes, files: v.files }])),
  }
  fs.writeFileSync(BASELINE, `${JSON.stringify(next, null, 2)}\n`, 'utf8')
  console.log(`基线已建立：${path.relative(ROOT, BASELINE)}（${Object.keys(next.skills).length} 个技能）`)
  process.exit(0)
}

if (!base) {
  console.error(`基线不存在：${BASELINE}。先跑一次 node scripts/skills-budget.mjs --init`)
  process.exit(2)
}

const rows = diffTable(only, base)
const failed = []
const warned = []
for (const r of rows) {
  if (r.new) continue
  if (r.delta > LIMITS.growthBytes) failed.push(`${r.name} 总量 +${fmt(r.delta)} > +1K（合并式落盘：新增必须配等量删除）`)
  if (r.entryDelta > LIMITS.growthBytes) failed.push(`${r.name} SKILL.md +${fmt(r.entryDelta)} > +1K（入口只做索引，细节进 references）`)
  if (r.over.length) warned.push(`${r.name} 超目标：${r.over.join('，')}（存量不追溯，但只许减不许增）`)
}

if (opt.json) {
  console.log(JSON.stringify({ generatedAt: new Date().toISOString(), limits: LIMITS, rows, failed, warned, dups: opt.dups ? duplicateBlocks(now) : undefined }, null, 2))
} else {
  const head = ['技能', 'SKILL.md', '行', '总 md', 'Δ 总量', '文件', '状态']
  const lines = [head.join('\t')]
  for (const r of rows) {
    const status = r.new ? 'NEW' : r.over.length ? 'WARN' : 'ok'
    lines.push([r.name, fmt(r.entryBytes), String(r.entryLines), fmt(r.mdBytes), r.new ? '—' : `${r.delta >= 0 ? '+' : ''}${fmt(r.delta)}`, String(r.files), status].join('\t'))
  }
  console.log(lines.join('\n'))
  const top = rows.filter((r) => !r.new).sort((a, b) => b.delta - a.delta).slice(0, 5)
  console.log(`\n最大增长：${top.map((r) => `${r.name} ${r.delta >= 0 ? '+' : ''}${fmt(r.delta)}`).join(' | ') || '无'}`)
  if (warned.length && !opt.quiet) {
    console.log(`\n超目标存量（${warned.length}）：`)
    for (const w of warned.slice(0, 8)) console.log(`  - ${w}`)
    if (warned.length > 8) console.log(`  … 另 ${warned.length - 8} 个`)
  }
  if (opt.dups) {
    const dups = duplicateBlocks(now)
    console.log(`\n跨技能重复段落（≥300 字符，${dups.length} 组）：`)
    for (const d of dups.slice(0, 10)) console.log(`  - ${d.a} ⇄ ${d.b} (${d.chars}) ${d.head}…`)
    if (dups.length > 10) console.log(`  … 另 ${dups.length - 10} 组`)
  }
  if (failed.length) {
    console.log('\nFAIL：')
    for (const f of failed) console.log(`  - ${f}`)
  } else {
    console.log('\nPASS：没有技能在未合并的情况下增长。')
  }
}

const strictFail = opt.strict && warned.length > 0
process.exit(failed.length || strictFail ? 1 : 0)
