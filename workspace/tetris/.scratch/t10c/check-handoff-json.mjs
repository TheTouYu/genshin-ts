import { readFileSync } from 'node:fs'
const t = readFileSync('docs/HANDOFF-multiplayer-20261205.md', 'utf8')
const m = t.match(/```json\n([\s\S]*?)\n```/)
if (!m) { console.error('no json block'); process.exit(1) }
const j = JSON.parse(m[1])
console.log('JSON 合法 keys=' + Object.keys(j).length)
console.log('stage=' + j.stage.slice(0, 60))
console.log('next[0]=' + j.next[0].slice(0, 50))
