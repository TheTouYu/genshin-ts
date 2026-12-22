#!/usr/bin/env node
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import ts from 'typescript'
const source = readFileSync(new URL('../src/shared/room.ts', import.meta.url), 'utf8')
  .replace("import { str } from 'genshin-ts/runtime/value'", '')
const compiled = ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ESNext } }).outputText
const R = await import('data:text/javascript;base64,' + Buffer.from(compiled).toString('base64'))
let checks = 0
const check = (actual, expected) => { assert.deepEqual(actual, expected); checks++ }
const vars = { invPack: [0n, 0n, 0n, 1n], invTgt: [0n, 0n, 0n, 1n], invTtl: [0n, 0n, 0n, 1n], tmpDup: 0n, tmpFree: -1n }
const f = {
  get: name => vars[name],
  set: (name, value) => { vars[name] = value },
  getCorrespondingValueFromList: (list, index) => { assert(index >= 0n && index <= 2n); return list[Number(index)] },
  modifyValueInList: (list, index, value) => { assert(index >= 0n && index <= 2n); list[Number(index)] = value },
  addition: (a, b) => a + b, subtraction: (a, b) => a - b,
  bitwiseAnd: (a, b) => a & b, bitwiseOr: (a, b) => a | b,
  leftShiftOperation: (a, b) => a << b, rightShiftOperation: (a, b) => a >> b,
  equal: (a, b) => a === b, greaterThan: (a, b) => a > b, logicalAndOperation: (a, b) => a && b,
  doubleBranch: (condition, yes, no) => condition ? yes() : no(),
}
const ref = Array.from({ length: 3 }, () => ({ pack: 0n, tgt: 0n, ttl: 0n }))
const compare = () => {
  for (let i = 0; i < 3; i++) {
    check(vars.invPack[i], ref[i].pack)
    check(vars.invTgt[i], ref[i].tgt)
    check(vars.invTtl[i], ref[i].ttl)
  }
  for (const name of ['invPack', 'invTgt', 'invTtl']) {
    assert.equal(vars[name].length, 4)
    assert.equal(vars[name][3], 1n)
  }
}
let seed = 0x5eed1234
const random = max => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed % max }
for (let round = 0; round < 5000; round++) {
  const index = random(3), i = BigInt(index), op = random(6)
  if (op === 0) {
    const id = BigInt(1 + random(15)), from = BigInt(1 + random(16)), tgt = BigInt(random(65536))
    const pack = id + (from << 4n)
    R.setSlot(f, vars.invPack, vars.invTgt, vars.invTtl, i, pack, tgt); ref[index] = { pack, tgt, ttl: 20n }
  } else if (op === 1) {
    R.tickInv(f, i); if (ref[index].ttl > 0n) ref[index].ttl--
  } else if (op === 2) {
    R.clearByIdx(f, vars.invPack, vars.invTgt, vars.invTtl, i); ref[index] = { pack: 0n, tgt: 0n, ttl: 0n }
  } else if (op === 3) {
    const tgt = BigInt(random(65536)); R.setTgtByIdx(f, vars.invTgt, i, tgt); ref[index].tgt = tgt
  } else if (op === 4) {
    const id = BigInt(1 + random(15))
    vars.tmpInvIdx = -1n // 旧 payload 只有命中时才有意义。
    for (let slot = 0; slot < 3; slot++) R.findSlot(f, vars.invPack, vars.invTgt, vars.invTtl, BigInt(slot), id)
    const hits = ref.map((slot, slotIndex) => ({ slot, slotIndex })).filter(({ slot }) => slot.ttl > 0n && (slot.pack & 15n) === id)
    check(vars.tmpInvIdx, hits.length ? BigInt(hits.at(-1).slotIndex) : -1n)
    if (hits.length) { const hit = hits.at(-1); check(vars.tmpInvIdx, BigInt(hit.slotIndex)); check(vars.tmpInvTgt, hit.slot.tgt); check(vars.tmpInvFrom, (hit.slot.pack >> 4n) & 31n) }
  } else {
    const id = BigInt(1 + random(15)); vars.tmpDup = 0n; vars.tmpFree = -1n
    for (let slot = 0; slot < 3; slot++) R.scanSlot(f, vars.invPack, vars.invTtl, BigInt(slot), id)
    check(vars.tmpDup, ref.some(slot => slot.ttl > 0n && (slot.pack & 15n) === id) ? 1n : 0n)
    check(vars.tmpFree, BigInt(ref.findIndex(slot => slot.ttl === 0n)))
  }
  compare()
}
R.setSlot(f, vars.invPack, vars.invTgt, vars.invTtl, 2n, 15n + (16n << 4n), 65535n); ref[2] = { pack: 271n, tgt: 65535n, ttl: 20n }; compare()
for (let tick = 0; tick < 21; tick++) { R.tickInv(f, 2n); if (ref[2].ttl > 0n) ref[2].ttl--; compare() }
console.log('ALL PASS: ' + checks + ' checks across 5000 deterministic operations, TTL expiry, pid16/from16, and sentinel preservation')
