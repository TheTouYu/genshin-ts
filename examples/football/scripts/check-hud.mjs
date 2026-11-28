/** Run the actual football Lua against a small strict UI host; export its render tree for review. */
import { createRequire } from 'node:module'
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const argv = process.argv.slice(2)
const arg = (key, fallback) => argv.includes(key) ? argv[argv.indexOf(key) + 1] : fallback
const require = createRequire(import.meta.url)
const pkg = arg('--fengari-root', process.env.GSTS_FENGARI_ROOT)
let fengari
try { fengari = require(pkg ? resolve(pkg, 'fengari') : 'fengari') }
catch { throw new Error('Lua runner needs fengari; pass --fengari-root <node_modules directory>.') }
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = fengari
const source = readFileSync(resolve(root, 'lua/fb-input.lua'), 'utf8')
const harness = readFileSync(resolve(root, 'tests-lua/hud-v4-host.lua'), 'utf8')
const checks = readFileSync(resolve(root, 'tests-lua/hud-v4-checks.lua'), 'utf8')
const output = resolve(arg('--out', '.scratch/football-v2/evidence/ui-v4'))
mkdirSync(output, { recursive: true })
const assets = JSON.parse(readFileSync(resolve(arg('--assets', 'examples/football/evidence/retest-20261128/01-ui.gil.ui.json')), 'utf8'))
const luaMap = (entries) => '{' + entries.map(([k,v]) => '['+JSON.stringify(k)+']='+v).join(',') + '}'
const assetsLua = 'HUD_ASSET_NAMES=' + luaMap(assets.controls.map(c=>[c.name,'true'])) + ';HUD_PREPLACED=' + luaMap(assets.added.map(c=>[c.name,JSON.stringify(c.kind)]))
const runs = [[1280, 720], [1600, 900], [2100, 900], [1997, 651], [3079,899], [844,390], [1920,1080]]
for (const [w, h] of runs) {
  const L = lauxlib.luaL_newstate()
  lualib.luaL_openlibs(L)
  const execute = text => {
    let status = lauxlib.luaL_loadstring(L, to_luastring(text))
    if (status === lua.LUA_OK) status = lua.lua_pcall(L, 0, 0, 0)
    if (status !== lua.LUA_OK) throw new Error(to_jsstring(lua.lua_tostring(L, -1)))
  }
  execute(`WIDTH=${w}; HEIGHT=${h}`)
  execute(assetsLua)
  execute(harness)
  execute(source)
  execute('OnStart()')
  execute(checks)
  execute('HUD_EXPORT = hudExport()')
  lua.lua_getglobal(L, to_luastring('HUD_EXPORT'))
  const data = JSON.parse(to_jsstring(lua.lua_tostring(L, -1)))
  lua.lua_getglobal(L, to_luastring('HUD'))
  lua.lua_getfield(L, -1, to_luastring('logs'))
  const messages = []
  for (let i = 1; i <= lua.lua_rawlen(L, -1); i++) {
    lua.lua_rawgeti(L, -1, i)
    messages.push(to_jsstring(lua.lua_tostring(L, -1)))
    lua.lua_pop(L, 1)
  }
  lua.lua_pop(L, 2)
  writeFileSync(resolve(output, `hud-${w}x${h}.log`), messages.join('\n') + '\n')
  writeFileSync(resolve(output, `hud-${w}x${h}.json`), JSON.stringify(data, null, 2))
  if (w === 1280 || w === 844) {
    // Interaction-state previews intentionally expand the edge panel first;
    // the normal render-tree export above remains the compact, folded 3D HUD.
    execute("hudToggleForce(); hudCheckGeometry('expanded'); HUD_EXPORT = hudExport()")
    lua.lua_getglobal(L, to_luastring('HUD_EXPORT'))
    writeFileSync(resolve(output, `hud-${w}x${h}-expanded.json`), to_jsstring(lua.lua_tostring(L, -1)))
    for (const [state, event] of [['hover', 'CursorEnter'], ['pressed', 'CursorDown']]) {
      execute(`hudClick(HUD.controls.fk_az_apply, '${event}'); HUD_EXPORT = hudExport()`)
      lua.lua_getglobal(L, to_luastring('HUD_EXPORT'))
      writeFileSync(resolve(output, `hud-${w}x${h}-${state}.json`), to_jsstring(lua.lua_tostring(L, -1)))
    }
    execute("hudClick(HUD.controls.fk_az_apply, 'CursorExit')")
    execute("hudToggleForce(); hudCheckGeometry('folded')")
  }
  execute('hudCheckInteractions()')
  console.log(`HUD ${w}x${h}: layout, 23 click actions, keyboard mirror, fold, resize, feedback PASS`)
  lua.lua_close(L)
}
{
  const L = lauxlib.luaL_newstate()
  lualib.luaL_openlibs(L)
  const execute = text => {
    let status = lauxlib.luaL_loadstring(L, to_luastring(text))
    if (status === lua.LUA_OK) status = lua.lua_pcall(L, 0, 0, 0)
    if (status !== lua.LUA_OK) throw new Error(to_jsstring(lua.lua_tostring(L, -1)))
  }
  execute('WIDTH=1280; HEIGHT=720')
  execute(assetsLua)
  execute(harness)
  execute('HUD.controls._plate_force = nil')
  execute(source)
  execute(`OnStart()
    assert(HUD.controls.fk_status.text == '界面资源未就绪：_plate_force', 'missing preplaced background visible message')
    assert(HUD.controls.hud_state.text:find('界面加载不完整', 1, true), 'missing preplaced background global warning')
    assert(#HUD.sent == 3 and HUD.sent[3].values[2] == 223, 'missing preplaced background keeps 23 input zones')
    local before = #HUD.sent
    hudClick(HUD.controls.fk_kick1)
    assert(#HUD.sent == before + 1 and HUD.sent[#HUD.sent].values[1] == 1, 'missing preplaced background keeps action input')`)
  lua.lua_close(L)
  console.log('HUD missing preplaced asset: visible warning and action input PASS')
}
console.log(`Render trees: ${output}`)
