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

test('2d-review links back to one host and gives the next session a feedback workflow',()=>{
  const dir=mkdtempSync(join(tmpdir(),'gsts-review-'))
  run(['--name','review','--dir',dir,'--profile','2d-review','--template','2d-ui','--no-git'])
  run(['--check','--dir',dir])
  const lock=JSON.parse(readFileSync(join(dir,'.agents/skills.lock.json'),'utf8'))
  assert.equal(lock.profile,'2d-review')
  assert.equal(new Set(lock.skills.map(x=>x.name)).size,19)
  for(const name of ['task-retrospective','dsh-session-history','skill-creator','game-workspace-bootstrap'])
    assert.equal(realpathSync(join(dir,'.agents/skills',name)),realpathSync(join(root,'.agents/skills',name)))
  assert.match(readFileSync(join(dir,'AGENTS.md'),'utf8'),/task-retrospective/)
  assert.match(readFileSync(join(dir,'docs/PLAYTEST.md'),'utf8'),/待真人试玩/)
})
test('2d-ui copies shared controls, one landscape and a tested entry without replacing edits', () => {
  const dir=join(mkdtempSync(join(tmpdir(),'gsts-ui-template-')),'game')
  const args=['--name','harbor','--dir',dir,'--no-git','--template','2d-ui']
  run([...args,'--dry-run'])
  assert(!existsSync(dir))
  run(args)
  run(['--check','--dir',dir])
  const data=p=>readFileSync(join(dir,p),'utf8')
  assert(data('lua/main.lua').includes('OnStart()'))
  assert.match(data('docs/CURRENT.md'),/lua\/game/)
  assert.equal(data('lua/ui/platform.lua'),readFileSync(join(root,'frameworks/qxqy-ui/lua/qxqy_ui/platform.lua'),'utf8'))
  assert.equal(data('lua/game/art.lua'),readFileSync(join(root,'frameworks/qxqy-ui/art/sea.lua'),'utf8'))
  assert(data('tests/play.lua').length>0)
  writeFileSync(join(dir,'lua/game/theme.lua'),'-- user theme\n')
  run(args)
  assert.equal(data('lua/game/theme.lua'),'-- user theme\n')
})
