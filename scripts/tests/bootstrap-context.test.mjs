// @status: active (2026-12-02; new-project short entry and shared-toolchain compatibility)
import test from 'node:test'
import assert from 'node:assert/strict'
import {mkdtempSync, readFileSync, writeFileSync, realpathSync, existsSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join, resolve, dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {spawnSync} from 'node:child_process'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
const script = join(root, 'scripts/bootstrap-game.mjs')
const run = args => {
  const result = spawnSync(process.execPath, [script, ...args], {cwd: root, encoding: 'utf8'})
  assert.equal(result.status, 0, result.stderr || result.stdout)
}

for (const toolchain of [false, true]) test(`new project and rerun preserve context; toolchain=${toolchain}`, () => {
  const dir = mkdtempSync(join(tmpdir(), 'gsts-context-compat-'))
  const args = ['--name', 'compat-game', '--title', '兼容验证', '--dir', dir, '--no-git',
    ...(toolchain ? ['--with-toolchain'] : [])]
  run(args)
  run(['--check', '--dir', dir])
  const project = JSON.parse(readFileSync(join(dir, '.agents/project.json'), 'utf8'))
  assert.equal(project.mapId, null)
  const lock = JSON.parse(readFileSync(join(dir, '.agents/skills.lock.json'), 'utf8'))
  assert.equal(lock.skills.length, 15)
  for (const skill of lock.skills) assert.equal(realpathSync(join(dir, '.agents/skills', skill.name)), realpathSync(skill.target))
  const current = join(dir, 'docs/CURRENT.md')
  assert.match(readFileSync(current, 'utf8'), /已有项目/)
  assert.match(readFileSync(join(dir, 'AGENTS.md'), 'utf8'), /当轮授权/)
  assert(existsSync(join(dir, toolchain ? 'game' : 'src')))
  if (toolchain) for (const name of ['src', 'dist', 'bin', 'types', 'node_modules', 'scripts', 'tools']) {
    assert.equal(realpathSync(join(dir, name)), realpathSync(join(root, name)))
  }
  const agents = join(dir, 'AGENTS.md')
  writeFileSync(current, 'custom current\n')
  writeFileSync(agents, 'custom agents\n')
  run(args)
  assert.equal(readFileSync(current, 'utf8'), 'custom current\n')
  assert.equal(readFileSync(agents, 'utf8'), 'custom agents\n')
})
