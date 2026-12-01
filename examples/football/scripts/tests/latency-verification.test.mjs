// @status: active (2026-12-01; isolated verification-cache and fail-closed checks)
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync, writeFileSync, mkdirSync, mkdtempSync} from 'node:fs'
import {resolve, join} from 'node:path'
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import {valueHash, same, dependencyFingerprint, stageKey, cacheRecord, cacheRecordValid,
  executeVerificationStage} from '../verify-latency-candidate.mjs'
import {withVerifiedCandidate} from '../deploy-latency-candidate.mjs'

const repo = fileURLToPath(new URL('../../../../', import.meta.url))
const evidence = join(repo, 'examples/football/evidence/efficiency-20261201/verification-tests')
mkdirSync(evidence, {recursive: true})
const temp = mkdtempSync(join(evidence, 'fixture-'))

test('successful comparison does not serialize diagnostic values', () => {
  const value = {toJSON() {throw new Error('successful comparison must not hash')}}
  assert.doesNotThrow(() => same(value, value, 'same'))
  assert.throws(() => same({x: 1n}, {x: 2n}, 'different'), /different.*actual=/)
})

test('candidate/source/dependency changes invalidate the stage key', () => {
  const inputs = {candidate: 'ball-a', source: 'source-a'}
  const key = stageKey('kernel', inputs, 'decoder-a')
  const record = cacheRecord(key, {passed: true})
  assert(cacheRecordValid(record, key))
  for (const changed of [stageKey('kernel', {...inputs, candidate: 'ball-b'}, 'decoder-a'),
    stageKey('kernel', {...inputs, source: 'source-b'}, 'decoder-a'),
    stageKey('kernel', inputs, 'decoder-b')]) assert(!cacheRecordValid(record, changed))
  // An actual-entry interface change does not enter a mathematical stage's key.
  assert.equal(stageKey('kernel', inputs, 'decoder-a'), key)
  assert.notEqual(stageKey('structure', inputs, 'decoder-a', 'policy-b'), key)
})

test('corrupt/failed/incomplete cache records are never accepted', () => {
  const record = cacheRecord('key', {passed: true})
  for (const bad of [null, {}, 'bad-json', {...record, status: 'FAIL'},
    {...record, result: {passed: false}}, {...record, integrity: 'broken'}]) assert(!cacheRecordValid(bad, 'key'))
})

test('missing/changed artifacts invalidate cached PASS', () => {
  const path = join(temp, 'artifact.json')
  writeFileSync(path, 'first')
  // valueHash is for structured values; file artifact hashes use raw bytes.
  const {createHash} = process.getBuiltinModule('node:crypto')
  const sha256 = createHash('sha256').update('first').digest('hex')
  const record = cacheRecord('key', {passed: true}, [{path, sha256}])
  assert(cacheRecordValid(record, 'key'))
  writeFileSync(path, 'changed')
  assert(!cacheRecordValid(record, 'key'))
  assert(!cacheRecordValid(cacheRecord('key', {passed: true}, [{path: path + '.missing', sha256}]), 'key'))
})

test('dependency fingerprint follows TS-backed imports and proto imports', () => {
  const entry = join(temp, 'entry.ts'), child = join(temp, 'child.ts')
  const proto = join(temp, 'main.proto'), imported = join(temp, 'common.proto')
  writeFileSync(entry, "import './child.js'\n")
  writeFileSync(child, 'export const answer = 1\n')
  writeFileSync(proto, 'syntax = "proto3"; import "common.proto";\n')
  writeFileSync(imported, 'syntax = "proto3";\n')
  const before = dependencyFingerprint([entry, proto])
  assert.equal(Object.keys(before.files).length, 4)
  writeFileSync(child, 'export const answer = 2\n')
  assert.notEqual(dependencyFingerprint([entry, proto]).digest, before.digest)
  const second = dependencyFingerprint([entry, proto])
  writeFileSync(imported, 'syntax = "proto2";\n')
  assert.notEqual(dependencyFingerprint([entry, proto]).digest, second.digest)
})

test('actual structure always executes even with valid PASS; force also executes', () => {
  const record = cacheRecord('key', {passed: true}), calls = []
  const execute = () => {calls.push('read-and-check'); return {passed: true}}
  assert.equal(executeVerificationStage({name: 'structure', mode: 'candidate', key: 'key', record, execute}).cacheHit, true)
  assert.equal(calls.length, 0)
  assert.equal(executeVerificationStage({name: 'structure', mode: 'actual', key: 'key', record, execute}).cacheHit, false)
  assert.equal(executeVerificationStage({name: 'structure', mode: 'candidate', key: 'key', record, execute, force: true}).cacheHit, false)
  assert.equal(calls.length, 2)
})

test('CLI rejects changed candidate/source/source file before cached checks', () => {
  const fixture = join(temp, 'cli'); mkdirSync(fixture)
  const source = join(fixture, 'source.gil'), output = join(fixture, 'candidate.gil'), sourceFile = join(fixture, 'entry.ts')
  writeFileSync(source, 'source'); writeFileSync(output, 'candidate'); writeFileSync(sourceFile, 'current-source')
  const {createHash} = process.getBuiltinModule('node:crypto')
  const sha = p => createHash('sha256').update(readFileSync(p)).digest('hex')
  const original = {source, output, sourceSha256: sha(source), sha256: sha(output), inputs: [], sources: []}
  const executable = join(repo, 'examples/football/scripts/verify-latency-candidate.mjs')
  for (const [label, change, expected] of [
    ['candidate', {sha256: 'old-candidate'}, /candidate SHA mismatch/],
    ['source', {sourceSha256: 'old-source'}, /source SHA mismatch/],
    ['source-file', {sources: [{path: sourceFile, sha256: 'old-source-file'}]}, /source-file SHA mismatch/]
  ]) {
    writeFileSync(join(fixture, 'candidate-manifest.json'), JSON.stringify({...original, ...change}))
    const result = spawnSync(process.execPath, [executable, fixture], {cwd: repo, encoding: 'utf8'})
    writeFileSync(join(evidence, label + '.log'), (result.stdout ?? '') + (result.stderr ?? ''))
    assert.notEqual(result.status, 0)
    assert.match(result.stderr, expected)
    assert.equal(JSON.parse(readFileSync(join(fixture, 'candidate-verification.json'))).status, 'FAIL')
  }
})

test('deployment verifies before mutations and failed verification cannot write', () => {
  const events = [], target = join(temp, 'fake-map.gil')
  writeFileSync(target, 'original')
  assert.throws(() => withVerifiedCandidate(() => {events.push('verify'); throw new Error('stale dependency')},
    () => {events.push('write'); writeFileSync(target, 'changed')}), /stale dependency/)
  assert.deepEqual(events, ['verify'])
  assert.equal(readFileSync(target, 'utf8'), 'original')
  withVerifiedCandidate(() => events.push('verify-again'), () => events.push('write-after-verification'))
  assert.deepEqual(events, ['verify', 'verify-again', 'write-after-verification'])
})
