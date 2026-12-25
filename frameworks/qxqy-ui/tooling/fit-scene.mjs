// @status: active (2026-12-25; original wide illustration to native UI primitives)
import { createRequire } from 'node:module'
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { createHash } from 'node:crypto'
import { resolveSimRoot } from './paths.mjs'

const [binary, image, dest, amount='2440'] = process.argv.slice(2)
const count = Number(amount)
if (!dest || !Number.isInteger(count) || count<100 || count>5000)
  throw Error('node fit-scene.mjs <compiled fit-primitives> <wide PNG> <new Lua file> [shape count]')
const root = resolveSimRoot(process.env.QXQY_SIMULATOR).root
const { createCanvas, loadImage } = createRequire(join(root, 'package.json'))('@napi-rs/canvas')
// File decoding respects the raster format even if embedded metadata mentions SVG.
const bytes = readFileSync(image), art = await loadImage(resolve(image))
if (Math.abs(art.width/art.height-16/9)>.03) throw Error('Scene must be 16:9, focal points on either side')
const w=480,h=270
const ctx = createCanvas(w,h).getContext('2d')
ctx.drawImage(art,0,0,w,h)
const raw = Buffer.from(ctx.getImageData(0,0,w,h).data)
ctx.fillStyle='#10355d'
ctx.fillRect(0,0,w,h)
// The centre is behind an opaque board. Spend detail on both visible illustration strips.
for(let y=0;y<h;y++) for(let x=0;x<w;x++) {
  const k=4*(y*w+x)
  if(raw[k+3]!==255) throw Error('Expected opaque image')
  raw[k+3] = x>w*.313 && x<w*.687 && y>h*.162 && y<h*.832 ? 24 : 255
}
const input = Buffer.concat([raw,Buffer.from(ctx.getImageData(0,0,w,h).data)])
const rows = execFileSync(resolve(binary), [w,h,count,5,1600,12,2947353].map(String),
  {input,encoding:'utf8',windowsHide:true,maxBuffer:4e6}).replaceAll('\r','')
if(rows.trim().split('\n').length!==count) throw Error('Unexpected primitive count')
const sha=createHash('sha256').update(bytes).digest('hex')
const source='-- '+sha+' / 480x270 / rect or ellipse in tenths, CCW degrees, ARGB\nreturn {\n'+rows+'}\n'
writeFileSync(dest,source,{flag:'wx'})
console.log(sha,count,dest)
