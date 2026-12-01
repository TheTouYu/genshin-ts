#!/usr/bin/env node
// 恢复 1073741834「方块大战」到 v6.64 的磁盘状态：.gil（Save+Temp）与 external_lua_file 脚本树。
//
// 背景（2026-12-01 事故）：只恢复 .gil 不够——地图的脚本是 external 引用，
// 脚本树被别的会话覆盖后，地图再对也只会加载别人的 main/模块（日志首行是 tetris-boot 而不是 build v6.49）。
// 并且编辑器/客户端进程还开着时，点试玩会把它内存里的图写回磁盘，覆盖任何恢复。
//
// 用法：
//   node workspace/tetris/tools/restore-device.mjs --check
//   node workspace/tetris/tools/restore-device.mjs --write [--force]
//
// 判据：地图 SHA16=00ED3A579CC037C8、44 条脚本、external config.lua=73170B、view_skill=64496B。
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'

const MAP_ID = '1073741834'
const LOCAL = 'C:/Users/Administrator/AppData/LocalLow/miHoYo/原神/BeyondLocal/110170759'
const SAVE_GIL = path.join(LOCAL, 'Beyond_Local_Save_Level', MAP_ID, `${MAP_ID}.gil`)
const TEMP_GIL = path.join(LOCAL, 'Temp', `${MAP_ID}.gil`)
const EXT = path.join(LOCAL, 'Beyond_Local_Save_Level', MAP_ID, 'external_lua_file', 'default_import_file', 'lua')
const REPO = path.resolve(process.cwd(), 'workspace/tetris/lua')
const GOLDEN = 'C:/Users/Administrator/Documents/GenshinTS-backups/tetris-v664c-20261201/candidate-final.gil'
const SHA16 = '00ED3A579CC037C8'
const SIZE = 1988499
const SCRIPT_COUNT = 44
const SUBST = {
  __GUID_CELL__: '1073741849',
  __GUID_HIT__: '1073741884',
  __GUID_STEXT__: '1073741922',
  __GUID_SETTLE__: '1073742107'
}

const args = process.argv.slice(2)
const has = (k) => args.includes(k)
const opt = (k, d) => {
  const i = args.indexOf(k)
  return i >= 0 && args[i + 1] ? args[i + 1] : d
}

const say = (...a) => console.log(...a)
const bad = []
const ok = (cond, msg) => { if (!cond) bad.push(msg) }
const sha16 = (file) => {
  const h = execFileSync('powershell', ['-NoProfile', '-Command', `(Get-FileHash -Algorithm SHA256 '${file}').Hash`], { encoding: 'utf8' }).trim()
  return h.slice(0, 16).toUpperCase()
}
const subst = (text) => {
  let t = text
  for (const [k, v] of Object.entries(SUBST)) t = t.split(k).join(v)
  return t
}

function running() {
  try {
    const out = execFileSync('tasklist', ['/FO', 'CSV', '/NH'], { encoding: 'utf8' })
    return ['YuanShen.exe', 'BeyondEditor.exe'].filter((n) => out.includes(n))
  } catch {
    return []
  }
}

function scriptList() {
  try {
    return execFileSync('node', ['dist/src/cli/gsts.js', 'assets:scripts', 'list', '--gil', SAVE_GIL], { encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 })
  } catch (e) {
    return String(e.stdout || '')
  }
}

function check() {
  ok(fs.existsSync(SAVE_GIL), `缺 ${SAVE_GIL}`)
  ok(fs.existsSync(TEMP_GIL), `缺 ${TEMP_GIL}`)
  if (fs.existsSync(SAVE_GIL)) {
    const st = fs.statSync(SAVE_GIL)
    ok(st.size === SIZE, `地图大小 ${st.size} != ${SIZE}`)
    ok(sha16(SAVE_GIL) === SHA16, `地图 SHA16 不符`)
  }
  if (fs.existsSync(TEMP_GIL)) {
    ok(fs.statSync(TEMP_GIL).size === SIZE, 'Temp 地图大小不符')
    ok(sha16(TEMP_GIL) === SHA16, 'Temp 地图 SHA16 不符（游戏会跑旧图）')
  }
  const list = scriptList()
  const count = (list.match(/guid=/g) || []).length
  ok(count === SCRIPT_COUNT, `脚本条数 ${count} != ${SCRIPT_COUNT}`)
  ok(/name=tetris_config .*external=73170B/.test(list), 'external config.lua 不是 73170B（脚本树未恢复）')
  ok(/name=tetris_view_skill .*external=64496B/.test(list), 'external view_skill.lua 不是 64496B')
  ok(/name=main_1 .*external=393635B/.test(list), 'external main.lua 不是 393635B')
  const extConfig = path.join(EXT, 'tetris', 'config.lua')
  ok(fs.existsSync(extConfig), '缺 external config.lua')
  if (fs.existsSync(extConfig)) ok(fs.statSync(extConfig).size === 73170, `external config.lua ${fs.statSync(extConfig).size} != 73170`)
  const procs = running()
  if (procs.length) bad.push(`进程还在跑：${procs.join(', ')}（先关闭；否则点试玩会把内存图写回）`)
}

function write() {
  if (!fs.existsSync(GOLDEN)) throw new Error(`缺 golden：${GOLDEN}`)
  const procs = running()
  if (procs.length && !has('--force')) {
    console.error(`拒绝写入：${procs.join(', ')} 还在跑。先关编辑器/游戏，或加 --force。`)
    process.exit(2)
  }
  for (const dst of [SAVE_GIL, TEMP_GIL]) fs.copyFileSync(GOLDEN, dst)

  const main = fs.readFileSync(path.join(REPO, 'main.lua'))
  fs.writeFileSync(path.join(EXT, 'main.lua'), main)
  fs.writeFileSync(path.join(EXT, 'main_2.lua'), main)
  const srcDir = path.join(REPO, 'tetris')
  const mods = fs.readdirSync(srcDir).filter((n) => n.endsWith('.lua'))
  for (const name of mods) {
    const text = subst(fs.readFileSync(path.join(srcDir, name), 'utf8'))
    fs.writeFileSync(path.join(EXT, 'tetris', name), text, 'utf8')
  }
  say(`wrote map x2 + ${mods.length} modules + main/main_2 → ${EXT}`)
}

if (has('--write')) {
  write()
  say('')
}
check()
if (bad.length) {
  say('FAIL')
  for (const b of bad) say(`  - ${b}`)
  process.exit(1)
}
say(`OK  地图 ${SIZE}B ${SHA16}，${SCRIPT_COUNT} 条脚本，external 树与仓库一致`)
say('真机判据：日志首行应是 build v6.49 fp=… modules=42；出现 tetris-boot/seat-stamp = 跑的是别的客户端')
