// @status: active (2026-11-30; private index, exact path scope, hooks preserved)
import { spawnSync } from 'node:child_process'
import { mkdtempSync, rmSync, existsSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve, relative, isAbsolute } from 'node:path'
import { fileURLToPath } from 'node:url'
import assert from 'node:assert/strict'

export function commitScoped({ cwd, paths, message, check = false }) {
  const run = (args, env = process.env, input) => {
    const r = spawnSync('git', args, { cwd, env, input, encoding: 'utf8', maxBuffer: 20e6 })
    if (r.status !== 0) throw Error(`git ${args[0]} failed (${r.status}): ${r.stderr || r.stdout}`)
    return r.stdout
  }
  const root = run(['rev-parse', '--show-toplevel']).trim()
  cwd = root
  const selected = [...new Set(paths.map(p => {
    assert(!isAbsolute(p) && !/[:*?\[\]]/.test(p), `Use exact repository-relative paths: ${p}`)
    const r = relative(root, resolve(root, p)).replaceAll('\\', '/')
    assert(r && !r.startsWith('../'), `Path escapes repository: ${p}`)
    return r
  }))]
  assert(selected.length, 'Provide at least one path')
  const before = run(['rev-parse', 'HEAD']).trim()
  const indexPath = run(['rev-parse', '--path-format=absolute', '--git-path', 'index']).trim()
  const staged = new Map(selected.map(p => [p, run(['ls-files', '-s', '-z', '--', p])]))
  const work = new Map(selected.map(p => [p, existsSync(join(root, p)) ?
    run(['hash-object', '--', p]).trim() : null]))
  const temp = mkdtempSync(join(tmpdir(), 'gsts-commit-'))
  const env = { ...process.env, GIT_INDEX_FILE: join(temp, 'index') }
  try {
    // Linux-origin names containing ':' can exist elsewhere in HEAD. This only
    // builds a temporary index; those paths are never checked out or changed.
    run(['-c', 'core.protectNTFS=false', 'read-tree', before], env)
    run(['add', '--', ...selected], env)
    const changed = run(['diff', '--cached', '--name-only', '-z', before], env).split('\0').filter(Boolean)
    assert(changed.every(p => selected.includes(p)), 'Private index contains out-of-scope changes')
    const tree = run(['write-tree'], env).trim()
    const report = { before, tree, paths: changed, check, indexIsolated: true }
    if (check || !changed.length) return report
    assert(message, 'Provide a commit message')
    assert.equal(run(['rev-parse', 'HEAD']).trim(), before, 'HEAD changed; rerun against current HEAD')
    // Normal git commit runs repository hooks against the private index.
    report.output = run(['commit', '-m', message], env)
    report.commit = run(['rev-parse', 'HEAD']).trim()
    assert.equal(run(['rev-parse', 'HEAD^']).trim(), before, 'Concurrent commit; inspect history')
    assert.equal(run(['rev-parse', 'HEAD^{tree}']).trim(), tree, 'Commit tree changed unexpectedly')
    // Reconcile only selected entries still identical to our starting snapshot.
    // Unrelated staged content stays in the real index throughout.
    const defaultEnv = { ...process.env, GIT_INDEX_FILE: indexPath }
    report.indexConflicts = []
    for (const p of changed) {
      if (run(['ls-files', '-s', '-z', '--', p], defaultEnv) !== staged.get(p)) {
        report.indexConflicts.push(p); continue
      }
      const entry = run(['ls-files', '-s', '-z', '--', p], env)
      if (entry) run(['update-index', '-z', '--index-info'], defaultEnv, entry)
      else run(['update-index', '--force-remove', '--', p], defaultEnv)
    }
    report.worktreeChangedDuringCommit = changed.filter(p => work.get(p) !==
      (existsSync(join(root, p)) ? run(['hash-object', '--', p]).trim() : null))
    return report
  } finally { rmSync(temp, { recursive: true, force: true }) }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2), split = args.indexOf('--')
  assert(split >= 0, 'Usage: node scripts/commit-scoped.mjs [--check] --message "..." -- path...')
  const flags = args.slice(0, split), mi = flags.indexOf('--message')
  console.log(JSON.stringify(commitScoped({ cwd: process.cwd(), paths: args.slice(split + 1),
    message: mi >= 0 ? flags[mi + 1] : undefined, check: flags.includes('--check') }), null, 2))
}
