// 结算键重叠核对：逐帧把 sbBtnHit 的框与其它所有控件框求交，报最大重叠比例。
// 用法：node check-settle-overlap.mjs [shotsDir]
import fs from 'node:fs'
import path from 'node:path'

const dir = process.argv[2] || 'docs/shots/v646b'
const frames = []
const walk = (d) => {
  for (const e of fs.readdirSync(d, { withFileTypes: true })) {
    const p = path.join(d, e.name)
    if (e.isDirectory()) walk(p)
    else if (e.name.endsWith('.frame.json')) frames.push(p)
  }
}
walk(dir)

const own = /^(sbBtn|容器节点|bg\d|menuWall|menuSky|menuFloor|helpScrim|helpFrame|charDim|settleScrim|roundScrim|stageDim)/
let bad = 0
for (const f of frames) {
  const j = JSON.parse(fs.readFileSync(f, 'utf8'))
  const ctls = (j.controls || []).filter((c) => c && c.box && c.box.width > 0 && c.box.height > 0)
  const key = ctls.find((c) => c.name === 'sbBtnHit')
  const rel = path.relative(dir, f).replace(/\.frame\.json$/, '')
  if (!key) { console.log(`-- ${rel}: 无结算键`); continue }
  const k = key.box
  const kA = k.width * k.height
  const hits = []
  for (const c of ctls) {
    if (own.test(c.name)) continue
    const b = c.box
    const ox = Math.min(k.left + k.width, b.left + b.width) - Math.max(k.left, b.left)
    const oy = Math.min(k.bottom + k.height, b.bottom + b.height) - Math.max(k.bottom, b.bottom)
    if (ox > 1 && oy > 1) hits.push({ name: c.name, ratio: (ox * oy) / kA, box: b })
  }
  hits.sort((a, b) => b.ratio - a.ratio)
  const worst = hits.filter((h) => h.ratio > 0.02)
  const tag = worst.length ? 'OVERLAP' : 'ok'
  if (worst.length) bad++
  console.log(`${tag === 'ok' ? '✓' : '✗'} ${rel} key=${fmt(k)}${worst.length ? ' ⚠ ' + worst.slice(0, 4).map((h) => `${h.name}@${(h.ratio * 100).toFixed(0)}%`).join(' ') : ''}`)
}
console.log(`\n${bad === 0 ? 'ALL CLEAN' : bad + ' 帧有重叠'} / ${frames.length} 帧`)

function fmt(b) {
  return `[${Math.round(b.left)},${Math.round(b.bottom)} ${Math.round(b.width)}x${Math.round(b.height)}]`
}
