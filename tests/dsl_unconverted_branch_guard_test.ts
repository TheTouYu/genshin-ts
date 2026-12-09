/**
 * DSL plain-if 护栏回归（2026-12-09 真机事故根因）。
 *
 * 事故：examples/tetris-lobby 的 21 个 plain if 写在普通 helper 与手写 f.listIterationLoop 回调里，
 * TS→GS 不做语句级转换 ⇒ .gs.ts 里仍是 JS if；而 gs_to_ir 是执行 .gs.ts 建图，条件拿到 IR 句柄
 * （恒 truthy）⇒ 只物化 then 分支，条件整棵丢失。真机表现：fullPairs 恒 4、coopVotes 恒 +1、大厅跳票。
 *
 * 本测试锁定的契约：
 *   ① helper 里条件依赖 DSL 句柄的 plain if → 编译期 error（带文件:行:列 + 所在函数 + 修法）；
 *   ② 事件 handler 内手写 f.listIterationLoop 回调体的 if → 做语句级转换（f.doubleBranch，breakLoop 留在分支内）；
 *   ②b 同一个 listIterationLoop 写在 helper 里（不进 transformHandler）→ 仍报错（不假装已转换）；
 *   ③ 事件 handler 体里的 if → 照常转换为 f.doubleBranch（不误报、不退化）；
 *   ④ 编译期常量 / 普通 JS 值上的 if → 保持合法（不误报）；
 *   ⑤ 条件调用返回 DSL 句柄的本地 helper → 间接依赖也要报错；
 *   ⑥ @gsts:allow-plain-if 逃生口可显式豁免误报；
 *   ⑦ 未覆盖的循环原语 f.finiteLoop 回调里的 plain if → 仍 fail-loud（提示写显式分支）。
 *
 * Run: npx tsx tests/dsl_unconverted_branch_guard_test.ts
 */

import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

import ts from 'typescript'

import { compileTsToGs } from '../src/compiler/ts_to_gs_pipeline.js'

const NL = String.fromCharCode(10)
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'gsts-dsl-if-guard-'))

type CompileOutcome = { ok: true; distFile: string } | { ok: false; message: string }

function writeFixture(name: string, lines: string[]): string {
  const dir = path.join(TMP, name)
  fs.mkdirSync(path.join(dir, 'src'), { recursive: true })
  fs.writeFileSync(path.join(dir, 'src', 'graph.ts'), lines.join(NL) + NL, 'utf8')
  return dir
}

async function compileFixture(dir: string): Promise<CompileOutcome> {
  try {
    await compileTsToGs({
      cfgDir: dir,
      cfg: { compileRoot: './src', entries: ['.'], outDir: './dist' }
    })
    return { ok: true, distFile: path.join(dir, 'dist', 'graph.gs.ts') }
  } catch (error) {
    return { ok: false, message: error instanceof Error ? error.message : String(error) }
  }
}

function countPlainIfs(source: string): number {
  const sf = ts.createSourceFile('out.gs.ts', source, ts.ScriptTarget.ESNext, true)
  let count = 0
  const visit = (node: ts.Node): void => {
    if (ts.isIfStatement(node)) count += 1
    ts.forEachChild(node, visit)
  }
  visit(sf)
  return count
}

async function main(): Promise<void> {
  // ① helper 内 plain if 依赖 DSL 句柄 → 必须编译期失败。
  const helperFixture = writeFixture('helper-plain-if', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    'function bump(f: any) {',
    "  if (f.equal(f.get('a'), 1n)) {",
    "    f.set('b', 2n)",
    '  }',
    '}',
    '',
    "g.server({ id: 1073741861 }).on('whenEntityIsCreated', (evt, f) => {",
    '  bump(f)',
    '})'
  ])
  const helperOutcome = await compileFixture(helperFixture)
  assert.equal(
    helperOutcome.ok,
    false,
    'helper plain if with DSL handle condition must fail loudly'
  )
  if (helperOutcome.ok) return
  const helperMessage = helperOutcome.message
  assert.match(helperMessage, /GSTS-DSL-PLAIN-IF-SWALLOWED/)
  assert.match(helperMessage, /graph\.ts:4:3/)
  assert.ok(
    helperMessage.includes('function bump'),
    'message must name the enclosing helper function'
  )
  assert.ok(helperMessage.includes('f.doubleBranch'), 'message must give the explicit-branch fix')
  assert.ok(
    helperMessage.includes('gs_to_ir'),
    'message must explain the execute-to-build semantics'
  )
  console.log('PASS ① helper plain if on DSL handle -> compile error with location/function/fix')

  // ② 事件 handler 内手写 f.listIterationLoop 回调体里的 if → 做语句级转换（事故里的第二类，7/21）。
  const loopFixture = writeFixture('loop-callback-plain-if', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    "g.server({ id: 1073741862, variables: { coopVotes: 0n } }).on('whenEntityIsCreated', (evt, f) => {",
    '  const players = f.getListOfPlayerEntitiesOnTheField()',
    '  f.listIterationLoop(players, (p: any, breakLoop: any) => {',
    '    if (f.equal(p, 1n)) {',
    "      f.set('coopVotes', f.addition(f.get('coopVotes'), 1n))",
    '      breakLoop()',
    '    }',
    '  })',
    '})'
  ])
  const loopOutcome = await compileFixture(loopFixture)
  assert.equal(
    loopOutcome.ok,
    true,
    'handler-level hand-written listIterationLoop callback must get statement-level conversion'
  )
  if (!loopOutcome.ok) return
  const loopGs = fs.readFileSync(loopOutcome.distFile, 'utf8')
  assert.ok(loopGs.includes('doubleBranch'), 'loop-callback if must be converted to f.doubleBranch')
  assert.equal(
    countPlainIfs(loopGs),
    0,
    'converted loop callback must not keep plain if statements'
  )
  assert.ok(loopGs.includes('breakLoop()'), 'breakLoop() must stay inside the converted branch')
  console.log(
    'PASS ② handler-level f.listIterationLoop callback if -> f.doubleBranch (breakLoop kept in branch)'
  )

  // ②b helper 函数里的 f.listIterationLoop 回调不会进 transformHandler（helper 整体不转换）→ 仍必须报错。
  const loopHelperFixture = writeFixture('loop-callback-in-helper', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    'function vote(f: any, players: any) {',
    '  f.listIterationLoop(players, (p: any) => {',
    '    if (f.equal(p, 1n)) {',
    "      f.set('coopVotes', 1n)",
    '    }',
    '  })',
    '}',
    '',
    "g.server({ id: 1073741870 }).on('whenEntityIsCreated', (evt, f) => {",
    '  vote(f, f.getListOfPlayerEntitiesOnTheField())',
    '})'
  ])
  const loopHelperOutcome = await compileFixture(loopHelperFixture)
  assert.equal(
    loopHelperOutcome.ok,
    false,
    'listIterationLoop callback inside an untransformed helper must still fail loudly'
  )
  if (loopHelperOutcome.ok) return
  assert.ok(
    loopHelperOutcome.message.includes('f.listIterationLoop'),
    'message must name the loop callback context'
  )
  console.log('PASS ②b listIterationLoop callback inside helper -> still compile error')

  // ③ 事件 handler 体里的 if → 正常转换，不报错、产物里没有 plain if。
  const handlerFixture = writeFixture('handler-if', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    "g.server({ id: 1073741863, variables: { a: 0n, b: 0n } }).on('whenEntityIsCreated', (evt, f) => {",
    "  if (f.equal(f.get('a'), 1n)) {",
    "    f.set('b', 1n)",
    '  }',
    '})'
  ])
  const handlerOutcome = await compileFixture(handlerFixture)
  assert.equal(
    handlerOutcome.ok,
    true,
    'event-handler if must keep compiling (statement-level conversion)'
  )
  if (!handlerOutcome.ok) return
  const handlerGs = fs.readFileSync(handlerOutcome.distFile, 'utf8')
  assert.ok(handlerGs.includes('doubleBranch'), 'handler if must be converted to f.doubleBranch')
  assert.equal(countPlainIfs(handlerGs), 0, 'converted handler must not keep plain if statements')
  console.log('PASS ③ event-handler if -> f.doubleBranch, no plain if, no false positive')

  // ④ 编译期常量 / 普通 JS 值上的 if → 不误报（helper 里保留 plain if 是合法的构建期分支）。
  const constFixture = writeFixture('const-if', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    'const ENABLE_EXTRA = false',
    'function tune(f: any) {',
    '  if (ENABLE_EXTRA) {',
    "    f.set('extra', 1n)",
    '  }',
    '}',
    '',
    "g.server({ id: 1073741864 }).on('whenEntityIsCreated', (evt, f) => {",
    '  tune(f)',
    '})'
  ])
  const constOutcome = await compileFixture(constFixture)
  assert.equal(constOutcome.ok, true, 'plain if on a compile-time JS constant must stay legal')
  console.log('PASS ④ plain if on compile-time JS value -> still legal (no false positive)')

  // ⑤ 条件调用返回 DSL 句柄的本地 helper → 也算危险（间接依赖）。
  const indirectFixture = writeFixture('indirect-helper', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    'function isReady(f: any) {',
    "  return f.equal(f.get('a'), 1n)",
    '}',
    'function check(f: any) {',
    '  if (isReady(f)) {',
    "    f.set('b', 1n)",
    '  }',
    '}',
    '',
    "g.server({ id: 1073741865 }).on('whenEntityIsCreated', (evt, f) => {",
    '  check(f)',
    '})'
  ])
  const indirectOutcome = await compileFixture(indirectFixture)
  assert.equal(
    indirectOutcome.ok,
    false,
    'plain if on a helper returning a DSL handle must fail loudly'
  )
  if (indirectOutcome.ok) return
  assert.ok(
    indirectOutcome.message.includes('function check'),
    'message must name the if-owning function'
  )
  console.log('PASS ⑤ plain if on local helper returning DSL handle -> compile error')

  // ⑥ @gsts:allow-plain-if 逃生口：明确声明条件与 IR 句柄无关时不阻塞编译。
  const suppressFixture = writeFixture('suppressed', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    'function tune(f: any) {',
    '  // @gsts:allow-plain-if: f here is a plain JS map, not the DSL handle',
    "  if (f.get('a')) {",
    "    f.set('b', 1n)",
    '  }',
    '}',
    '',
    "g.server({ id: 1073741866 }).on('whenEntityIsCreated', (evt, f) => {",
    '  tune(f)',
    '})'
  ])
  const suppressOutcome = await compileFixture(suppressFixture)
  assert.equal(suppressOutcome.ok, true, '@gsts:allow-plain-if must suppress the diagnostic')
  console.log('PASS ⑥ @gsts:allow-plain-if escape hatch works')

  // ⑦ 未覆盖的循环原语 f.finiteLoop 回调（本次只补了 listIterationLoop）→ 仍必须 fail-loud，
  // 提示用户改显式 f.doubleBranch，而不是继续静默吞条件。
  const finiteLoopFixture = writeFixture('finite-loop-callback', [
    "import { g } from 'genshin-ts/runtime/core'",
    '',
    "g.server({ id: 1073741872, variables: { tmp: 0n } }).on('whenEntityIsCreated', (evt, f) => {",
    '  f.finiteLoop(0n, 10n, (i: any) => {',
    '    if (f.equal(i, 3n)) {',
    "      f.set('tmp', 1n)",
    '    }',
    '  })',
    '})'
  ])
  const finiteLoopOutcome = await compileFixture(finiteLoopFixture)
  assert.equal(
    finiteLoopOutcome.ok,
    false,
    'plain if inside an unconverted f.finiteLoop callback must fail loudly'
  )
  if (finiteLoopOutcome.ok) return
  assert.ok(
    finiteLoopOutcome.message.includes('f.finiteLoop'),
    'message must name the unconverted loop primitive'
  )
  console.log(
    'PASS ⑦ plain if inside f.finiteLoop callback -> compile error (explicit branch required)'
  )

  fs.rmSync(TMP, { recursive: true, force: true })
  console.log('PASS dsl unconverted-branch guard: 8/8 scenarios')
}

main().catch((error) => {
  console.error(error)
  process.exitCode = 1
})
