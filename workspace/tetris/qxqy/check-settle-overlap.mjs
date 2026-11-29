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
// 不算占用的还有两类（2026-11-29 加，否则误报淹掉真问题）：
//   · 不可见控件（visible=false 的模板残留）；
//   · **空文本 textbox**：顶栏/底栏是整条横幅的文字控件，框很宽但 text='' ⇒ 屏幕上什么也没有
//     （itopBanner/topBanner/ibotBanner/botBanner 就是这一类，压上去不算重叠）。
const isDeco = (c) => {
  if (!c.visible) return true
  if (c.kind === 'textbox' && !String(c.text || '').trim()) return true
  return false
}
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
    if (isDeco(c)) continue
    const b = glyphBox(c)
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

// 文本控件按**估算字宽**算占用：文字框常常是一整条横幅（menuBig 387..1212、ihud 276..1004），
// 但字形只占中间一段（居中 + 字号决定）。只比框会把"其实没压到字"的地方全判成重叠（本会话踩过：
// 标题大字、双盘战况行、说明页提示胶囊全都误报）。中文字宽 ≈ 字号，英文/数字 ≈ 0.55×字号。
function glyphBox(c) {
  if (c.kind !== 'textbox') return c.box
  const txt = String(c.text || '')
  const fs0 = c.fontSize || 20
  let w = 0
  for (const ch of txt) w += /[\u4e00-\u9fff\uff00-\uffef]/.test(ch) ? fs0 : fs0 * 0.55
  w = Math.min(c.box.width, Math.ceil(w) + fs0 * 0.4)
  const h = Math.min(c.box.height, Math.ceil(fs0 * 1.5))
  const cx = c.box.left + c.box.width / 2
  const cy = c.box.bottom + c.box.height / 2
  return { left: cx - w / 2, bottom: cy - h / 2, width: w, height: h }
}
