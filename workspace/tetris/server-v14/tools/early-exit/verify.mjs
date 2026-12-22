// Read only. Recheck the two approved records after merging other graphs or scripts.
// node server-v14/tools/early-exit/verify.mjs <combined.gil> <defer-directory>

import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

import { readFieldBytes, readFieldMessages } from '../../../../../dist/src/injector/binary.js'
import { loadGiaProto } from '../../../../../dist/src/injector/proto.js'

assert.equal(process.argv.length, 4, 'expected <combined.gil> <defer-directory>')
const repo = fileURLToPath(new URL('../../../../../', import.meta.url))
const input = resolve(process.argv[2])
const ref = (file) => resolve(process.argv[3], file)
const sha = (bytes) => createHash('sha256').update(bytes).digest('hex')
const expected = JSON.parse(readFileSync(ref('summary.json'), 'utf8'))
const baseline = readFileSync(ref('candidate.gil'))
const combined = readFileSync(input)
assert.equal(sha(baseline), expected.candidate)
assert.equal(expected.perPlayerSeconds, 61)
const proto = loadGiaProto()
function record(bytes, id) {
  const section = readFieldBytes(bytes.subarray(20, -4), 10)
  const records = readFieldMessages(section, 1).filter(
    (r) => Number(proto.nodeGraphMessage.decode(readFieldBytes(r, 1)).id.id) === id
  )
  assert.equal(records.length, 1)
  return Buffer.from(records[0])
}
for (const [id, file] of [
  [1073741825, 'after.json'],
  [1073741828, 'clock.json']
]) {
  const target = record(combined, id)
  assert(target.equals(record(baseline, id)), 'record changed ' + id)
  const report = JSON.parse(readFileSync(ref(file), 'utf8'))
  assert.equal(report.input.sha256, expected.candidate)
  const parsed = JSON.parse(
    execFileSync(
      process.execPath,
      [
        '--import',
        'tsx',
        'tools/parse-gil-node-graph.ts',
        input,
        '--graph',
        String(id),
        '--max-items',
        id === 1073741825 ? '120' : '20',
        '--json'
      ],
      {
        cwd: repo,
        encoding: 'utf8',
        maxBuffer: 32 * 1024 * 1024,
        env: { ...process.env, TSX_TSCONFIG_PATH: resolve(repo, 'tsconfig.tsx.json') }
      }
    )
  )
  assert.equal(parsed.input.sha256, sha(combined))
  assert.deepEqual(parsed.graph, report.graph)
  const g = parsed.graph
  console.log(
    g.name,
    g.nodes.length,
    'nodes,',
    g.flow.length,
    'flow,',
    g.dataflow.length,
    'data, SHA',
    sha(target)
  )
}
assert(readFileSync(input).equals(combined))
console.log('PASS settlement and per-player clock', sha(combined))
