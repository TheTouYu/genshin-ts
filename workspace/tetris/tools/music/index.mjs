// Derive a small, offline lookup from the public track metadata, never execute upstream JS.
// https://github.com/fengzhou0w0/miliastra-beydmusic-player/blob/main/data/meta.js
// node tools/music/index.mjs path/to/meta.js new-output.json
import assert from 'node:assert/strict'
import { readFileSync, writeFileSync } from 'node:fs'

const [input, output] = process.argv.slice(2)
const text = readFileSync(input, 'utf8')
const meta = JSON.parse(text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1))
const categories = {101: '探索', 102: '战斗', 103: '任务', 104: '其他'}
const list = Object.values(meta).map(t => {
  const {bgmId: id, wemId: wem, name: title, categoryId, durationMs} = t
  const category = categories[categoryId]
  assert([id, wem].every(x => Number.isSafeInteger(x) && x > 0))
  assert(title && !/['\\\r\n]/.test(title) && category && Number.isFinite(durationMs) && durationMs >= 1000)
  return {id, wem, title, category, ms: Math.floor(durationMs / 1000) * 1000}
}).sort((a, b) => a.id - b.id)
assert(list.length && ['id', 'wem'].every(k => new Set(list.map(t => t[k])).size === list.length))
writeFileSync(output, '[\n' + list.map(t => '  ' + JSON.stringify(t)).join(',\n') + '\n]\n', {flag:'wx'})
console.log(list.length, 'tracks →', output)
