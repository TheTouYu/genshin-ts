#!/usr/bin/env node
// 技能树完整性闸门：磁盘上的技能文件必须与 git 索引一致（防止「目录还在、文件被清空」）。
//
// 背景（2026-12-01）：六个技能目录（game-from-scratch / genshin-ts-asset-operations /
// dsl-nodegraph-development / gil-node-graph-reading / debug-log-investigator / verify-injection）
// 在磁盘上被清空，而目录本身还在 —— 技能加载器于是把它们当空技能，模型完全看不到内容。
// 起因是删带目录联接（junction）的临时工程时用了 `rmdir /s`/`Remove-Item -Recurse`：
// PowerShell 5 有跟随联接删目标的已知行为。恢复靠 `git cat-file` 逐文件写回。
//
// 用法：node scripts/check-skills-integrity.mjs [--json]
// 退出码：0 = 一致；1 = 有缺失/空技能；2 = 无法读取 git 索引。
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const SKILLS = path.join(ROOT, '.agents', 'skills')

function gitFiles() {
  try {
    return execFileSync('git', ['ls-files', '.agents/skills'], { cwd: ROOT, encoding: 'utf8' })
      .split('\n')
      .filter((line) => line.trim())
  } catch {
    return null
  }
}

const files = gitFiles()
if (files === null) {
  console.error('[error] 读不到 git 索引（git ls-files 失败）；本机根目录可能被枚举锁阻塞')
  process.exit(2)
}

const missing = []
const bySkill = new Map()
for (const file of files) {
  const parts = file.split('/')
  if (parts.length < 3) continue
  const skill = parts[2]
  bySkill.set(skill, (bySkill.get(skill) || 0) + 1)
  if (!file.endsWith('.json') && !fs.existsSync(path.join(ROOT, file))) missing.push(file)
}

const empty = []
for (const [skill, count] of bySkill) {
  if (count === 0) continue
  const dir = path.join(SKILLS, skill)
  try {
    if (!fs.statSync(dir).isDirectory()) continue
  } catch {
    empty.push(skill)
    continue
  }
  let disk = 0
  const walk = (d) => {
    for (const entry of fs.readdirSync(d, { withFileTypes: true })) {
      if (entry.isDirectory()) walk(path.join(d, entry.name))
      else disk++
    }
  }
  try {
    walk(dir)
  } catch {
    disk = 0
  }
  if (disk === 0) empty.push(skill)
}

if (process.argv.includes('--json')) {
  console.log(JSON.stringify({ skills: bySkill.size, missing, empty }, null, 2))
} else {
  console.log(`skills=${bySkill.size} tracked=${files.length} missing=${missing.length} empty=${empty.length}`)
  for (const file of missing.slice(0, 20)) console.log(`  missing ${file}`)
  for (const skill of empty) console.log(`  empty   ${skill}`)
  if (!missing.length && !empty.length) console.log('OK 技能树与 git 索引一致')
}
process.exit(missing.length || empty.length ? 1 : 0)
