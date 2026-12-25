#!/usr/bin/env node
// log-tail.mjs — 快速摘要最新 Beyond_Debug_Log（只读；给「无画面/报错」排查用，避免每次 find/strings 全盘扫）
// 用法: node tools/log-tail.mjs [--uid <id>] [--grep <词>] [--lines 40] [--dir <Beyond_Debug_Log>]
import { readdirSync, statSync, readFileSync } from 'node:fs'
import { join } from 'node:path'

const args = process.argv.slice(2)
const opt = (n, d) => { const i = args.indexOf(n); return i >= 0 && args[i + 1] ? args[i + 1] : d }
const uid = opt('--uid', process.env.GSTS_PLAYER_ID)
if (!opt('--dir') && !uid) {
  console.error('Specify --dir <Beyond_Debug_Log> or --uid <player>')
  process.exit(2)
}
const dir = opt('--dir') ?? join(process.env.USERPROFILE || process.env.HOME,
  'AppData/LocalLow/miHoYo/原神/BeyondLocal', uid, 'Beyond_Debug_Log')
const limit = Number(opt('--lines', '40'))
if (!Number.isSafeInteger(limit) || limit < 1) throw new Error('Expected --lines to be a positive integer')
const grep = opt('--grep', null)

const files = readdirSync(dir).filter((f) => f.endsWith('.gia'))
  .map((f) => ({ f, m: statSync(join(dir, f)).mtimeMs })).sort((a, b) => b.m - a.m)
if (!files.length) { console.error('no .gia in ' + dir); process.exit(2) }
const newest = files[0]
const buf = readFileSync(join(dir, newest.f))
// .gia 里的文本是「长度前缀 + UTF-8」，直接抽可打印串即可（比完整解码快 1~2 个数量级）
const text = buf.toString('utf8').replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '\n')
const lines = text.split(/\r?\n/).map((s) => s.trim()).filter((s) => s.length > 3)
const keys = [/attempt to/, /bad argument/, /stack traceback/, /module FAIL/, /platform fail/,
  /canvas /, /input map:/, /scene (push|pop)/, /build /, /game boot ok/, /error/i]
const hits = lines.filter((l) => (grep ? l.toLowerCase().includes(grep.toLowerCase()) : keys.some((r) => r.test(l))))
console.log('# ' + newest.f + '  (' + buf.length + 'B, ' + new Date(newest.m).toLocaleTimeString() + ')')
for (const l of hits.slice(-limit)) console.log(l)
if (!hits.length) console.log('(no matched lines; use --grep or --lines)')
