import { test } from 'node:test'
import assert from 'node:assert/strict'
import { join, resolve } from 'node:path'
import { resolveDeployPaths } from './deploy-paths.mjs'

test('accepts both LocalLow and the legacy game directory', () => {
  const base = resolve('fixture/LocalLow')
  const gameRoot = join(base, 'miHoYo', '原神')
  assert.deepEqual(resolveDeployPaths({ GSTS_LOCALLOW_DIR: base }), { gameRoot, localLowRoot: base })
  assert.deepEqual(resolveDeployPaths({ GSTS_LOCALLOW_DIR: gameRoot }), { gameRoot, localLowRoot: base })
})

test('resolves the current operating system default', () => {
  const result = resolveDeployPaths({ LOCALAPPDATA: join(resolve('fixture'), 'Local'), HOME: resolve('fixture/home') })
  assert.equal(result.gameRoot, join(result.localLowRoot, 'miHoYo', '原神'))
  if (process.platform === 'win32') assert.equal(result.localLowRoot, join(resolve('fixture'), 'LocalLow'))
})
