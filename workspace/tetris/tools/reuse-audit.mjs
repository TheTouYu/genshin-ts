// Read only names under the project's experiment roots; never run or import a candidate.
import { execFileSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { dirname, relative, resolve, sep } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const args = process.argv.slice(2)
const roots = ['.scratch', '.gsts', 'server-v14/.scratch']
function names(...args) {
  return execFileSync('git', ['ls-files', '-z', ...args], {
    cwd: root, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024,
  }).split('\0').filter(Boolean)
}

// Check the public navigation against the index, not just this developer's local copies.
if (args[0] === '--check') {
  const index = resolve(root, 'docs/REUSE.md')
  const tracked = new Set(names('--cached', '--', '.'))
  const {checkRoutes}=await import('./iteration.mjs')
  console.log('Iteration routes',checkRoutes(undefined,tracked))
  const {checkShared}=await import('../../../frameworks/qxqy-ui/tooling/check-shared.mjs')
  console.log('Shared modules',checkShared())
  const {checkReview}=await import('./review-links.mjs')
  console.log('Review sources',checkReview())
  const links = new Set(['docs/REUSE.md'])
  for (const [, href] of readFileSync(index, 'utf8').matchAll(/\]\(([^)]+)\)/g)) {
    if (/^(?:https?:|#)/.test(href)) continue
    const file = resolve(dirname(index), href.split('#')[0])
    links.add(relative(root, file).split(sep).join('/'))
  }
  for (const file of links) {
    if (!tracked.has(file) || !existsSync(resolve(root, file)) || roots.some(dir => file.startsWith(dir + '/'))) {
      console.error('Missing, untracked or experimental target:', file)
      process.exitCode = 1
    }
  }
  console.log(`Checked ${links.size} reuse paths against Git and working tree`)
} else {
  if (args.length > 1) throw new Error('Usage: node tools/reuse-audit.mjs [path-fragment | --check]')
  // Include ignored files too: ignoring the scratch area must not hide the only copy.
  const tracked = new Set(names('--cached', '--', ...roots))
  const groups = new Map()
  const skip = /^(?:node_modules|dist|sim|ws-run|candidate|live-backup|live-inject-stage|deploy-backup|release-v\d+|v\d+-verify|devrun|_archive|before|tmp|\.scratch|__pycache__)(?:-|$)/i
  for (const file of [...tracked, ...names('--others', '--', ...roots)]) {
    const dir = roots.find(path => file.startsWith(path + '/'))
    if (!dir || !file.includes(args[0] ?? '') || !/\.(?:md|lua|[mc]?js|ts|py|sh|ps1)$/i.test(file)) continue
    const parts = file.slice(dir.length + 1).split('/')
    const name = parts.pop()
    if (parts.some(part => skip.test(part)) || name.endsWith('.gs.ts')) continue
    const key = dir + '/' + (parts[0] ?? '(root)')
    if (!groups.has(key)) groups.set(key, { scope: key, tracked: 0, notes: 0, code: 0 })
    const row = groups.get(key)
    if (tracked.has(file)) row.tracked++
    else if (name.endsWith('.md')) row.notes++
    else row.code++
    if (args.length) console.log(tracked.has(file) ? 'tracked' : 'local  ', file)
  }
  console.table([...groups.values()].sort((a, b) => b.notes - a.notes || b.code - a.code))
  console.log('notes/code = local candidates, not validated assets. Filter with a path fragment; --check verifies docs/REUSE.md.')
}
