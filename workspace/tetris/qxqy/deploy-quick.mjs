#!/usr/bin/env node
// 常规 Lua 反馈迭代：一次构建、差量更新、真实源码回读、网页重新加载。
import { spawnSync } from 'node:child_process'
import { writeFileSync, readFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const args = process.argv.slice(2)
const started = performance.now()
const webFlag = args.indexOf('--web-url')
const webUrl = webFlag >= 0 ? args[webFlag + 1] : 'http://127.0.0.1:4173'
const deployArgs = args.filter((arg, index) => arg !== '--no-web'
  && (webFlag < 0 || (index !== webFlag && index !== webFlag + 1)))
const result = spawnSync(process.execPath, [join(root, 'qxqy/deploy.mjs'), '--device', ...deployArgs], {
  cwd: root,
  encoding: 'utf8',
  maxBuffer: 32 * 1024 * 1024,
  env: { ...process.env, QXQY_SIMULATOR: process.env.QXQY_SIMULATOR || 'H:/@home/h/miliastra-beyond-simulator' }
})
const log = join(root, 'device-package/deploy-quick.log')
writeFileSync(log, (result.stdout || '') + (result.stderr || ''))
if (result.error || result.status !== 0) throw new Error('部署失败，完整日志 ' + log + '\n' + (result.stderr || result.error))
console.log((result.stdout || '').split('\n').filter(line => /lua compile|模块更新|模块登记|源码回读|挂载：|双址：|backup=/.test(line)).join('\n'))

if (!args.includes('--no-web')) {
  async function api(path, body) {
    const response = await fetch(new URL(path, webUrl), {
      method: body ? 'POST' : 'GET',
      headers: { 'content-type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(5000)
    })
    const data = await response.json()
    if (!response.ok || !data.ok) throw new Error('网页模拟器 ' + path + ' 失败 ' + JSON.stringify(data))
    return data.value
  }
  const before = await api('/api/state')
  await api('/api/open', { path: 'tetris.save.json', expectedWorkspace: root })
  if (before.play.running) {
    await api('/api/play', { action: 'stop', args: {} })
    await api('/api/play', { action: 'start', args: { canvasId: before.play.canvasId } })
  }
  const state = await api('/api/state')
  const disk = JSON.parse(readFileSync(join(root, 'tetris.save.json'), 'utf8'))
  function sources(value, out = []) {
    if (!value || typeof value !== 'object') return out
    if (typeof value.source === 'string' && value.path) out.push(value)
    for (const [key, child] of Object.entries(value)) if (key !== 'source') sources(child, out)
    return out
  }
  const expected = sources(disk)
  const loaded = sources(state.snapshot.save)
  if (!expected.length || expected.length !== loaded.length || expected.some(script =>
    !loaded.some(actual => actual.path === script.path && actual.source === script.source))) {
    throw new Error('网页源码与存档不一致')
  }
  console.log('网页源码回读 ' + loaded.length + ' 份一致，running=' + state.play.running)
}
console.log('部署总耗时 ' + ((performance.now() - started) / 1000).toFixed(2) + ' s（目标 60 s）')
