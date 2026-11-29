// 从帧数据里为「结算键」找每屏都空的槽位（只看"会遮住/会挡住点击"的控件）。
// 过滤原则：
//   · 排除铺满画布的背景（>85% 面积）；
//   · 排除纯文字控件（名字以 i/txt 开头、或 *Banner* / *Text*），它们看着是文字，框大但只有字占位；
//   · 其余（热区/卡/面板/板/按钮）都算占用。
// 用法：node probe-settle-slots.mjs <shotsDir>
import fs from 'node:fs'
import path from 'node:path'

const dir = process.argv[2] || 'docs/shots/v646d'
const files = []
const walk = (d) => {
  for (const e of fs.readdirSync(d, { withFileTypes: true })) {
    const p = path.join(d, e.name)
    if (e.isDirectory()) walk(p)
    else if (e.name.endsWith('.frame.json')) files.push(p)
  }
}
walk(dir)

const KW = 170
const KH = 34
const INSET = 16
const SLOTS = {
  bl: (W, H) => [INSET, INSET],
  br: (W, H) => [W - INSET - KW, INSET],
  tl: (W, H) => [INSET, H - INSET - KH],
  tr: (W, H) => [W - INSET - KW, H - INSET - KH],
  ml: (W, H) => [INSET, Math.round(H / 2 - KH / 2)],
  mr: (W, H) => [W - INSET - KW, Math.round(H / 2 - KH / 2)],
  ctop: (W, H) => [Math.round(W / 2 - KW / 2), H - INSET - KH],
  cbot: (W, H) => [Math.round(W / 2 - KW / 2), INSET],
  navbelow: (W, H) => [W - 320, H - 140],
}

const isText = (n) => /^(i|txt)/.test(n) || /Banner|Text|Label|Hint|Note|Eyebrow|Copy|Title|Sub/i.test(n)
const isHit = (n) => /hit|ph[ln]|pt[ln]|pe[ln]|pep|pbp|btn|Btn|Zone/i.test(n)

const rows = []
for (const f of files) {
  const j = JSON.parse(fs.readFileSync(f, 'utf8'))
  const rel = path.relative(dir, f).replace(/\.frame\.json$/, '').split(path.sep)
  const canvas = rel[0]
  const screen = rel[1]
  const W = j.canvas?.width
  const H = j.canvas?.height
  const area = W * H
  const ctls = (j.controls || []).filter((c) => {
    if (!c || !c.box || !(c.box.width > 0) || !(c.box.height > 0)) return false
    if (/^sbBtn/.test(c.name)) return false
    const d = c.box
    if (d.width * d.height > area * 0.85) return false          // 背景/整屏遮罩
    if (isText(c.name) && !isHit(c.name)) return false           // 文字控件不算遮挡
    if (/^(容器节点)$/.test(c.name)) return false
    return true
  })
  const verdict = {}
  for (const [name, fn] of Object.entries(SLOTS)) {
    const [l, b] = fn(W, H)
    const box = { left: l, bottom: b, width: KW, height: KH }
    const hits = []
    for (const c of ctls) {
      const d = c.box
      const ox = Math.min(box.left + box.width, d.left + d.width) - Math.max(box.left, d.left)
      const oy = Math.min(box.bottom + box.height, d.bottom + d.height) - Math.max(box.bottom, d.bottom)
      if (ox > 1 && oy > 1) hits.push(`${c.name}@${((ox * oy) / (KW * KH) * 100).toFixed(0)}%`)
    }
    verdict[name] = hits
  }
  rows.push({ canvas, screen, W, H, verdict })
}

const screens = [...new Set(rows.map((r) => r.screen))]
for (const s of screens) {
  console.log(`\n== ${s}`)
  const mine = rows.filter((r) => r.screen === s)
  for (const name of Object.keys(SLOTS)) {
    const bad = mine.filter((r) => r.verdict[name].length)
    const worst = bad.length ? Math.max(...bad.map((r) => Math.max(...r.verdict[name].map((h) => parseInt(h.split('@')[1]))))) : 0
    if (bad.length === 0) console.log(`  ✓ ${name} 全 ${mine.length} 画布空`)
    else {
      const sample = bad.slice(0, 3).map((r) => `${r.canvas}:${r.verdict[name].slice(0, 3).join(',')}`).join(' | ')
      console.log(`  ${worst <= 10 ? '△' : '✗'} ${name} ${bad.length}/${mine.length} 撞(最大${worst}%) → ${sample}`)
    }
  }
}
