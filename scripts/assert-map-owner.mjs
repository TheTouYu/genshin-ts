#!/usr/bin/env node
// 写地图前的所有权闸门：确认目标 mapId 是本工程自己创建的，不是别人的生产地图。
//
// 用法：node scripts/assert-map-owner.mjs --map-id 1073741834 [--dir .] [--json]
// 依据：<dir>/.agents/project.json  { "name": "...", "mapId": 1073741834 }
//   - 先 `gsts maps:create --name <工程名>` 建自己的地图
//   - 再 `node scripts/bootstrap-game.mjs --set-map <id> --dir .` 登记
// 退出码：0 = 是本工程地图；1 = 未登记/不匹配（禁止任何 --write）。
import fs from 'node:fs'
import path from 'node:path'

const args = process.argv.slice(2)
const has = (k) => args.includes(k)
const val = (k, d = null) => {
  const i = args.indexOf(k)
  return i >= 0 && args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : d
}

const json = has('--json')
const dir = path.resolve(val('--dir', process.cwd()))
const mapId = Number(val('--map-id'))
const marker = path.join(dir, '.agents', 'project.json')
const fail = (msg) => {
  if (json) console.log(JSON.stringify({ ok: false, dir, mapId, error: msg }, null, 2))
  else console.error(`assert-map-owner: ${msg}`)
  process.exit(1)
}

if (!Number.isFinite(mapId) || mapId <= 0) fail('需要 --map-id <数字>')
if (!fs.existsSync(marker)) fail(`${dir} 不是 bootstrap 工程（缺 .agents/project.json）；先跑 bootstrap-game.mjs`)
let project
try {
  project = JSON.parse(fs.readFileSync(marker, 'utf8'))
} catch (e) {
  fail(`project.json 解析失败：${e.message}`)
}
if (!project.mapId) {
  fail(
    `工程「${project.name}」还没登记地图。先 \`gsts maps:create --name "${project.name}"\` 建自己的地图，` +
      `再 \`node scripts/bootstrap-game.mjs --set-map <id> --dir .\``
  )
}
if (Number(project.mapId) !== mapId) {
  fail(
    `拒绝写入：mapId=${mapId} 不是本工程的地图（本工程 mapId=${project.mapId}）。` +
      '别人的地图只能 list/inspect 只读；要改造它请先复制成自己的地图。'
  )
}

if (json) console.log(JSON.stringify({ ok: true, dir, mapId, project: project.name }, null, 2))
else console.log(`OK  mapId=${mapId} 属于工程「${project.name}」（${dir}）`)
