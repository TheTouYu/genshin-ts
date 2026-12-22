#!/usr/bin/env node
// Execute production DSL helpers with scalar operations and compare existing ordering semantics.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import ts from 'typescript'
const source = readFileSync(new URL('../src/shared/room.ts', import.meta.url), 'utf8').replace("import { str } from 'genshin-ts/runtime/value'", '')
const js = ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ESNext } }).outputText
const R = await import('data:text/javascript;base64,' + Buffer.from(js).toString('base64'))
const bit = pid => 1n << BigInt(pid - 1)
const reference = (players, mode, picks) => {
  const ps = [...players].sort((a, b) => a - b), n = ps.length
  const n1 = mode === 1 && n >= 2 ? Math.floor(n / 2) : n, n2 = n - n1
  const team = [[], []]
  if (mode === 0) team[0] = ps.slice()
  else {
    for (const pid of ps) {
      if (picks[pid].team === 1) team[team[0].length < n1 ? 0 : 1].push(pid)
      if (picks[pid].team === 2) team[team[1].length < n2 ? 1 : 0].push(pid)
    }
    for (const pid of ps) if (picks[pid].team === 0) team[team[0].length < n1 ? 0 : 1].push(pid)
  }
  const out = [], used = new Set()
  for (let s = 0; s < n; s++) {
    const t = s < n1 ? 0 : 1, count = t ? n2 : n1, relative = s - (t ? n1 : 0)
    const any = count % 2 === 1 && relative === count - 1, pref = 1 + relative % 2
    let selected = 0, best = 0
    for (const pid of [...team[t]].sort((a, b) => a - b)) {
      if (used.has(pid)) continue
      const role = picks[pid].role, rank = any || role === pref ? 3 : role === 0 ? 2 : 1
      if (rank > best) { selected = pid; best = rank }
    }
    out.push(selected); used.add(selected)
  }
  return out
}
const makeFrame = vars => ({
  get: name => name === 'pidByBit' ? R.PID_BY_BIT : vars[name], set: (name, value) => { vars[name] = value },
  getCorrespondingValueFromList: (list, i) => list[i],
  localVariable: (_type, initial = 0n) => { let v = initial; return { get value() { return v }, set(value) { v = value } } },
  finiteLoop: (start, end, body) => { for (let i = start; i <= end; i++) body(i) },
  doubleBranch: (condition, yes, no) => condition ? yes() : no(),
  addition: (a, b) => a + b, subtraction: (a, b) => a - b, multiplication: (a, b) => a * b, division: (a, b) => a / b, moduloOperation: (a, b) => a % b,
  bitwiseAnd: (a, b) => a & b, bitwiseOr: (a, b) => a | b, leftShiftOperation: (a, b) => a << b, rightShiftOperation: (a, b) => a >> b,
  equal: (a, b) => a === b, lessThan: (a, b) => a < b, lessThanOrEqualTo: (a, b) => a <= b, greaterThan: (a, b) => a > b, greaterThanOrEqualTo: (a, b) => a >= b,
  logicalAndOperation: (a, b) => a && b, logicalOrOperation: (a, b) => a || b, logicalNotOperation: a => !a,
})
const lookup = makeFrame({})
for (let mask = 0; mask <= 65535; mask++) {
  assert.equal(R.firstPid(lookup, BigInt(mask)), BigInt(32 - Math.clz32(mask & -mask)))
}
let count = 0
const check = (players, mode, picks) => {
  const vars = { mode: BigInt(mode), nPlayers: BigInt(players.length), partMask: players.reduce((m, p) => m | bit(p), 0n), teamLo: 0n, teamHi: 0n, roleLo: 0n, roleHi: 0n, ordLo: 0n, ordHi: 0n }
  for (const pid of players) for (const [name, key] of [['team', 'team'], ['role', 'role']]) {
    const value = BigInt(picks[pid][key]); vars[name + (pid === 16 ? 'Hi' : 'Lo')] |= value << BigInt(pid === 16 ? 0 : (pid - 1) * 2)
  }
  const f = makeFrame(vars)
  R.arrangePlayers(f, f)
  const actual = players.map((_, s) => Number(((s < 6 ? vars.ordLo : vars.ordHi) >> BigInt((s < 6 ? s : s - 6) * 5)) & 31n))
  assert.deepEqual(actual, reference(players, mode, picks), JSON.stringify({ players, mode, picks }))
  assert.equal(new Set(actual).size, players.length)
  for (const pid of players) {
    R.ordRemoveMask(f, f, bit(pid))
    const rest = players.slice(1).map((_, s) => Number(((s < 6 ? vars.ordLo : vars.ordHi) >> BigInt((s < 6 ? s : s - 6) * 5)) & 31n))
    assert.deepEqual(rest, actual.filter(p => p !== pid))
    vars.ordLo = 0n; vars.ordHi = 0n; actual.forEach((p, s) => { vars[s < 6 ? 'ordLo' : 'ordHi'] |= BigInt(p) << BigInt((s < 6 ? s : s - 6) * 5) })
  }
  count++
}
for (let n = 1; n <= 4; n++) for (let code = 0; code < 9 ** n; code++) {
  const players = [1, 5, 12, 16].slice(0, n), picks = {}; let value = code
  for (const pid of players) { picks[pid] = { team: value % 3, role: Math.floor(value / 3) % 3 }; value = Math.floor(value / 9) }
  for (const mode of [0, 1]) check(players, mode, picks)
}
let seed = 0x5eed4321
const random = max => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed % max }
for (let trial = 0; trial < 10000; trial++) {
  const n = 1 + random(8), pool = Array.from({ length: 16 }, (_, i) => i + 1), players = [], picks = {}
  for (let i = 0; i < n; i++) { const pid = pool.splice(random(pool.length), 1)[0]; players.push(pid); picks[pid] = { team: random(3), role: random(3) } }
  check(players, random(2), picks)
}
console.log('ALL PASS: ' + count + ' production-helper ordering cases, exhaustive preferences for 1..4 players, 10000 random cases, pid16 and stable removal')
