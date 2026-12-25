#!/usr/bin/env node
/**
 * 构建入口（替代原先 package.json 里的内联 shell 链）。
 *
 * 为什么需要它 —— 一个**静默丢改动**的事故（2026-09-16 复现并修复）：
 *
 *   原先的链是
 *     prebuild: 删 dist.tmp → cpSync(dist → dist.tmp) 播种 → （tsc 失败时仍会写入 tsbuildinfo）
 *     build:    tsc --outDir dist.tmp --tsBuildInfoFile <同一个info> && rm -rf dist && rename
 *
 *   触发序列：
 *     ① 改了源码 A，构建因**其它文件**的类型错误失败（exit≠0）→ rename 被 `&&` 短路，
 *        dist 未更新；**但 tsc 已经把 tsbuildinfo 推进了**，其中记着「A 已 emit」。
 *     ② 修掉那个类型错误，再构建：prebuild **删掉 dist.tmp**（连同 ① 里 A 的那份 emit），
 *        重新从**旧的 dist** 播种；tsc 读 tsbuildinfo 认为 A 没变 → **跳过 emit**。
 *     ③ 整目录替换 → dist 里的 A 是播种进来的旧副本 → **A 的改动永久消失，且构建报成功**。
 *
 *   根因不是"增量构建不可靠"，而是**两个状态描述的不是同一份产物**：
 *     dist        = 最后一次**成功**的构建
 *     tsbuildinfo = 最后一次**尝试**的构建
 *
 *   修复 = 恢复这个不变量：
 *     · tsc 写**暂存**增量态（staging），提交态（committed）在构建期间保持不动；
 *     · 只有 dist.tmp 成功替换成 dist 之后，才把 staging 提升为 committed；
 *     · 任何一步失败 → 丢弃 staging，提交态仍然**精确描述当前 dist**，
 *       下次构建因此会重新 emit 变更过的文件（而不是跳过）。
 */


import fs from 'node:fs'
import path from 'node:path'
import { spawnSync } from 'node:child_process'
import { publish, remove, explicitFiles } from './build-publish.mjs'
import { copyBuildAssets } from './postbuild.mjs'

const root = process.cwd()
const cache = path.join(root, 'node_modules/.cache/gsts')
const committed = path.join(cache, 'tsconfig.tsbuildinfo')
const staged = path.join(cache, 'tsconfig.staging.tsbuildinfo')
const dist = path.join(root, 'dist')
const tmp = path.join(root, 'dist.tmp')
const lock = path.join(root, '.gsts-build.lock')
const config = path.join(cache, 'explicit-inputs.json')

function compile(project) {
  const result = spawnSync(process.execPath, [
    path.join(root, 'node_modules/typescript/bin/tsc'),
    '-p', project, '--outDir', tmp, '--tsBuildInfoFile', staged
  ], { cwd: root, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 })
  if (result.error) throw result.error
  const output = result.stdout + result.stderr
  if (output) process.stdout.write(output)
  return { ok: result.status === 0, output }
}

async function build() {
  fs.mkdirSync(cache, { recursive: true })
  if (fs.existsSync(dist + '.previous')) {
    throw new Error('Check dist.previous and dist before retrying a previously interrupted build')
  }
  remove(tmp)
  remove(staged)
  const clean = process.argv.includes('--clean') || !fs.existsSync(committed) ||
    !fs.existsSync(path.join(dist, 'src/cli/gsts.js'))
  if (!clean) {
    fs.cpSync(dist, tmp, { recursive: true })
    fs.copyFileSync(committed, staged)
  }
  let result = compile('tsconfig.json')
  if (!result.ok && /\bTS18003\b/.test(result.output)) {
    const files = await explicitFiles(root)
    console.log('[build] TS18003 fallback:', files.length, 'explicit files')
    fs.writeFileSync(config, JSON.stringify({ extends: path.join(root, 'tsconfig.json'), include: [], files }))
    remove(staged)
    result = compile(config)
  }
  if (!result.ok) throw new Error('tsc failed, previous dist retained')
  copyBuildAssets(tmp)
  publish({ dist, tmp, staged, committed })
  console.log('[build] published ' + (clean ? 'full' : 'incremental') + ' build')
}

fs.writeFileSync(lock, String(process.pid), { flag: 'wx' })
try {
  await build()
} finally {
  try {
    remove(config)
    remove(staged)
  } finally {
    fs.unlinkSync(lock)
  }
}
