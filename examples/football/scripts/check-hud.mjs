/** Run the actual football Lua against a small strict UI host; export its render tree for review. */
import { createRequire } from 'node:module'
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import assert from 'node:assert/strict'
import {executeGraph} from './server-graph-runner.mjs'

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
    assert(HUD.sent[#HUD.sent].values[2] == 223, 'missing preplaced background keeps 23 input zones')
    local before = #HUD.sent
    hudClick(HUD.controls.fk_kick1)
    assert(#HUD.sent == before + 1 and HUD.sent[#HUD.sent].values[1] == 1, 'missing preplaced background keeps action input')`)
  lua.lua_close(L)
  console.log('HUD missing preplaced asset: visible warning and action input PASS')
}
{
  const L = lauxlib.luaL_newstate(); lualib.luaL_openlibs(L)
  const execute = text => {
    let status=lauxlib.luaL_loadstring(L,to_luastring(text))
    if(status===lua.LUA_OK)status=lua.lua_pcall(L,0,0,0)
    if(status!==lua.LUA_OK)throw Error(to_jsstring(lua.lua_tostring(L,-1)))
  }
  execute('WIDTH=844; HEIGHT=390');execute(assetsLua);execute(harness)
  execute('HUD.pid=nil; HUD.pauseReplies=true');execute(source)
  execute(`OnStart()
    local n=#HUD.sent
    HUD.listeners.KeyboardCraftspersonKey7Down()
    assert(#HUD.sent==n, 'unknown seat cannot send force')
    assert(HUD.controls.fk_status.text:find('分配玩家席位',1,true), 'identity message describes actual missing state')
    OnUpdate(1.1); assert(#HUD.sent==n+1, 'late join requests roster')
    hudPushSeat(2,true)
    hudClick(HUD.controls._fold_hit)
    hudClick(HUD.controls.fk_az_p5)
    hudClick(HUD.controls.fk_az_yp)
    hudClick(HUD.controls.fk_az_zm)
    HUD.listeners.KeyboardCraftspersonKey7Down()
    local sent=HUD.sent[#HUD.sent]
    assert(sent.name=='fb_force' and sent.values[1]==2 and math.abs(sent.values[3]-1.25)<1e-8 and math.abs(sent.values[4]+.3)<1e-8, 'full displayed tuple, including vertical and side values')
    local n2=#HUD.sent
    HUD.listeners.KeyboardCraftspersonKey7Down(); assert(#HUD.sent==n2,'one outstanding request')
    hudClick(HUD.controls.fk_az_ym)
    OnUpdate(1.1)
    local retry=HUD.sent[#HUD.sent]
    assert(retry.name=='fb_force', 'bounded retry')
    for i=1,6 do assert(retry.values[i]==sent.values[i], 'retry is immutable tuple') end
    HUD_FORCE_EXPORT=string.format('[%d,%.9f,%.9f,%.9f,%.9f,%d]',table.unpack(sent.values))
    HUD.serverHandlers.fb_input('fb_input',{-101,sent.values[6]})
    assert(HUD.controls.fk_status.text=='服务器已接收本组施力','ack visible')
    local n3=#HUD.sent; OnUpdate(1.1); assert(#HUD.sent==n3,'ack stops retries')
    OnDestroy()
  `)
  lua.lua_getglobal(L,to_luastring('HUD_FORCE_EXPORT'))
  const tuple=JSON.parse(to_jsstring(lua.lua_tostring(L,-1)))
  writeFileSync(resolve(output,'force-lua-tuple.json'),JSON.stringify(tuple))
  const graphPath=arg('--force-graph',null)
  if(graphPath){
    const graph=JSON.parse(readFileSync(graphPath,'utf8')).graph
    const w={self:1082130445,players:[11,55],vars:new Map([[1082130445,{fb_player1_e:11,fb_player2_e:55}],[1077936163,{fb_rpx:0,fb_rpz:2,fb_dt:Math.fround(1/15)}],[11,{}],[55,{fb_force_req:0,fb_f_seq:0}]]),characters:new Map([[55,[155]]]),positions:new Map([[155,[0,0,0]]]),writes:[],replies:[],timers:[],prints:[]}
    executeGraph(graph,w,{signal:'fb_force',params:tuple})
    const v=w.vars.get(55),dt=w.vars.get(1077936163).fb_dt
    assert(Math.abs(v.fb_fy*3*dt-8.75)<1e-5,'actual Lua tuple reaches production graph vertical impulse')
    assert(Math.abs(v.fb_fx*3*dt-4.2)<1e-5,'actual Lua side tuple reaches production graph')
    executeGraph(graph,w,{signal:'fb_force',params:tuple});assert.equal(v.fb_f_seq,1,'actual Lua retry deduplicated')
  }
  lua.lua_close(L)
  console.log('HUD late join / nil PlayerSelf / wrapped seat / full tuple / immutable retry / acknowledgement / teardown PASS')
}
console.log(`Render trees: ${output}`)
