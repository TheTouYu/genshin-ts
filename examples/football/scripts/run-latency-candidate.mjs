#!/usr/bin/env node
// @status: active (2026-12-01; one command, isolated compilation and complete verification)
// node examples/football/scripts/run-latency-candidate.mjs <evidence-dir> [--build] [--force]
// --write delegates SHA-locked deployment; --write-docs explicitly closes release status.
import assert from 'node:assert/strict'
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs'
import {resolve, join} from 'node:path'
import {pathToFileURL} from 'node:url'
import {repoRoot, runLoggedStage} from './prepare-latency-candidate.mjs'
import {readReleaseContext} from './sync-release-status.mjs'

export function runPipeline({dir, build = false, force = false, details = false,
  write = false, writeDocs = false, root = repoRoot, execute = runLoggedStage, now = Date.now}) {
  assert(!writeDocs || write, '--write-docs requires --write and successful actual readback')
  mkdirSync(dir, {recursive: true})
  const started = now(), stages = [], targetMs = 600000
  const report = {status: 'RUNNING', targetMs, stages, deployed: false, gameVerified: false}
  const stage = (name, args, command) => execute({name, args, command, cwd: root,
    stages, logPath: join(dir, 'pipeline-' + name + '.log'), targetMs})
  try {
    // Validate status inputs before a deployment can write either saved map.
    // Candidate-only runs deliberately have no dependency on release context.
    if (write) readReleaseContext(dir, {required: true, root})
    // This process imports no dist modules. An explicitly requested build must
    // finish before the prepare/verify/deploy subprocesses load any dist code.
    if (build) {
      if (process.platform === 'win32') stage('build', ['/d', '/s', '/c', 'npm run build'],
        process.env.ComSpec ?? 'cmd.exe')
      else stage('build', ['run', 'build'], 'npm')
    }
    stage('prepare', ['examples/football/scripts/prepare-latency-candidate.mjs', dir,
      '--compile', ...(force ? ['--force'] : [])])
    stage('verify', ['examples/football/scripts/verify-latency-candidate.mjs', dir,
      ...(force ? ['--force'] : []), ...(details ? ['--details'] : [])])
    const proof = JSON.parse(readFileSync(join(dir, 'candidate-verification.json'), 'utf8'))
    assert.equal(proof.status, 'PASS', 'candidate verification did not produce PASS')
    if (write) {
      stage('deploy', ['examples/football/scripts/deploy-latency-candidate.mjs', dir, '--write'])
      stage('status', ['examples/football/scripts/sync-release-status.mjs', dir,
        ...(writeDocs ? ['--write-docs'] : [])])
      const text = readFileSync(join(dir, 'pipeline-status.log'), 'utf8').trim()
      const status = JSON.parse(text.slice(text.lastIndexOf('\n') + 1))
      assert.equal(status.state, 'deployed', 'release status is incomplete; inspect actual readback proof')
      report.deployed = true
    }
    report.status = write ? 'DEPLOYED-STRUCTURE-VERIFIED' : 'CANDIDATE-VERIFIED'
    const manifest = JSON.parse(readFileSync(join(dir, 'candidate-manifest.json'), 'utf8'))
    report.sha256 = manifest.sha256
    report.bytes = manifest.bytes
    return report
  } catch (error) {
    report.status = 'FAIL'
    report.error = error.message
    throw error
  } finally {
    report.durationMs = now() - started
    report.overTarget = report.durationMs > targetMs
    report.softTimeoutExceeded = report.overTarget
    writeFileSync(join(dir, 'pipeline-report.json'), JSON.stringify(report, null, 2) + '\n', 'utf8')
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const args = process.argv.slice(2)
  const flags = new Set(['--build', '--force', '--details', '--write', '--write-docs'])
  assert(args.every(a => !a.startsWith('--') || flags.has(a)), 'unknown runner option')
  const dir = resolve(args.find(a => !a.startsWith('--')) ?? 'examples/football/evidence/latency-20261201')
  try {
    const report = runPipeline({dir, build: args.includes('--build'), force: args.includes('--force'),
      details: args.includes('--details'), write: args.includes('--write'), writeDocs: args.includes('--write-docs')})
    console.log(JSON.stringify({status: report.status, durationMs: report.durationMs,
      targetMs: report.targetMs, overTarget: report.overTarget, sha256: report.sha256,
      bytes: report.bytes, stages: report.stages.map(({name, status, durationMs}) =>
        ({name, status, durationMs})), report: join(dir, 'pipeline-report.json')}))
  } catch (error) {
    console.error(JSON.stringify({status: 'FAIL', error: error.message,
      report: join(dir, 'pipeline-report.json')}))
    process.exitCode = 1
  }
}
