#!/usr/bin/env node
// qxqy/run-l0.mjs —— L0 headless 单测的 **Win11 可执行入口**
// 为什么要有它：tests-lua/run_all.lua 用 io.popen('ls ...') 枚举用例，Windows 上没有 ls ⇒
// 直接跑会「no tests found」（误判成零用例）。这里用 Node 枚举、逐个 lua 执行、汇总退出码。
// 用法：node qxqy/run-l0.mjs [关键词] 或 --only=hp_trail_test,element_view_test（精确、缺一即停）
// 判据：全部退出码 0 ⇒ 自身退出 0；否则打印失败清单并退出 1。
import { readdirSync, existsSync, writeFileSync, mkdirSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..')
const LUA = process.env.LUA_BIN
  || ['E:/tools/lua53/lua53.exe', 'lua5.3', 'lua'].find((p) => p.includes('/') ? existsSync(p) : true)
  || 'lua'

const filter = process.argv[2] || ''
const only = filter.startsWith('--only=') ? filter.slice(7).split(',') : null
const files = readdirSync(join(root, 'tests-lua'))
  .filter((f) => /(_test|_audit)\.lua$/.test(f))
  .filter((f) => only ? only.includes(f.slice(0,-4)) : !filter || f.includes(filter))
  .sort()

if (only && (only.length !== files.length || new Set(only).size !== only.length)) {
  console.error('unknown or duplicate L0 names: ' + filter)
  process.exit(1)
}
if (files.length === 0) { console.error('no tests matched: ' + filter); process.exit(1) }

// Windows 上没有 ls：把 view_*.lua 清单写进 manifest，供依赖 ls 的用例读取（见 tpl_contract_test）
mkdirSync(join(root, '.scratch'), { recursive: true })
const manifest = join(root, '.scratch/l0-manifest.txt')
writeFileSync(manifest, readdirSync(join(root, 'lua/tetris'))
  .filter((f) => f.startsWith('view_') && f.endsWith('.lua'))
  .sort().map((f) => 'lua/tetris/' + f).join('\n') + '\n', 'utf8')
for (const k of ['QXQY_LUA_MANIFEST', 'TETRIS_ROOT']) process.env[k] = k === 'TETRIS_ROOT' ? '.' : manifest

const t0 = Date.now()
const failed = []
for (const f of files) {
  const r = spawnSync(LUA, [join('tests-lua', f)], { cwd: root, encoding: 'utf8' })
  const out = ((r.stdout || '') + (r.stderr || '')).trim()
  if (r.status !== 0) {
    failed.push(f)
    console.log('FAIL ' + f)
    console.log('     ' + out.split('\n').slice(-4).join('\n     '))
  } else {
    const last = out.split('\n').filter(Boolean).pop() || ''
    console.log('ok   ' + f.padEnd(38) + (last ? '  ' + last.slice(0, 90) : ''))
  }
}

const dt = ((Date.now() - t0) / 1000).toFixed(1)
console.log('\nL0 ' + (failed.length ? 'FAIL' : 'PASS') + '  ' + (files.length - failed.length) + '/' + files.length
  + '  ' + dt + 's' + (failed.length ? '  失败: ' + failed.join(', ') : ''))
process.exit(failed.length ? 1 : 0)
