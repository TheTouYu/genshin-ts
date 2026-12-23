// Isolated local service + Chromium, no modifications to the working playlist.
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync, existsSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'
import assert from 'node:assert/strict'
import { createPicker } from './server.mjs'

const home = mkdtempSync(join(tmpdir(),'bgm-ui-'))
const out = process.argv[2] || home
mkdirSync(out,{recursive:true})
const {server,health} = await createPicker({data:home})
assert.equal(health.available,health.total,'run with GENSHIN_GAME_DIR pointing to the game')
server.listen(0,'127.0.0.1')
await once(server,'listening')
const url = 'http://127.0.0.1:' + server.address().port
const chrome = process.env.CHROME || ['C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'].find(existsSync) || 'chromium'
const browser = spawn(chrome,['--headless','--mute-audio','--no-first-run','--disable-background-networking',
  '--remote-debugging-port=0','--user-data-dir=' + join(home,'browser'), 'about:blank'],{windowsHide:true})
let ws
try {
  const endpoint = await new Promise((resolve,reject) => {
    browser.on('error',reject)
    browser.on('exit',() => reject(Error('browser exited')))
    browser.stderr.on('data',d => {
      const m = /DevTools listening on ws:\/\/(127\.0\.0\.1:\d+)/.exec(d.toString())
      if (m) resolve('http://' + m[1])
    })
    setTimeout(() => reject(Error('browser startup timeout')),12000).unref()
  })
  const [tab] = await (await fetch(endpoint + '/json/list')).json()
  ws = new WebSocket(tab.webSocketDebuggerUrl)
  await once(ws,'open')
  let serial = 0
  const pending = new Map(), errors = []
  ws.onmessage = ({data}) => {
    const m = JSON.parse(data)
    if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description)
    if (m.id) { pending.get(m.id)?.(m); pending.delete(m.id) }
  }
  function send(method,params = {}) {
    return new Promise((resolve,reject) => {
      const id = ++serial
      const timer = setTimeout(() => reject(Error(method + ' timed out')),10000)
      pending.set(id,m => {
        clearTimeout(timer)
        if (m.error) reject(Error(m.error.message))
        else resolve(m.result)
      })
      ws.send(JSON.stringify({id,method,params}))
    })
  }
  const ev = async expression => {
    const r = await send('Runtime.evaluate',{expression,returnByValue:true,userGesture:true,awaitPromise:true})
    if (r.exceptionDetails) throw Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text)
    return r.result.value
  }
  async function wait(expr, timeout = 8000) {
    const until = Date.now() + timeout
    while (Date.now() < until) {
      if (await ev(expr)) return
      await delay(60)
    }
    throw Error('timeout: ' + expr + ' ' + JSON.stringify(await ev('[document.body.innerText.slice(0,180),document.querySelector("audio")?.error?.message]')) + errors)
  }
  const click = selector => ev('document.querySelector(' + JSON.stringify(selector) + ').click()')
  const size = (width,height) => send('Emulation.setDeviceMetricsOverride',{width,height,deviceScaleFactor:1,mobile:false})
  async function shot(name) {
    await ev('document.fonts.ready.then(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r(1)))))')
    const {data} = await send('Page.captureScreenshot',{format:'png'})
    writeFileSync(join(out,name + '.png'),Buffer.from(data,'base64'))
  }
  await send('Runtime.enable')
  await size(1366,820)
  await send('Page.navigate',{url})
  await wait('document.querySelectorAll("#library .row").length === ' + health.total)
  await shot('home')
  const initial = await ev('list().slice()')
  // Probe PCM inside Chromium before the muted output. The user's volume is untouched.
  await ev('window.ctx = new AudioContext(); window.meter = ctx.createAnalyser(); ctx.createMediaElementSource(audio).connect(meter).connect(ctx.destination); ctx.resume()')
  const input = (id,value) => ev("$('" + id + "').value=" + JSON.stringify(value) + ";$('" + id + "').dispatchEvent(new Event('input'))")
  await input('start','15')
  await click('#library .row .sound')
  await wait('audio.currentTime > 15.05 && !audio.paused && audio.readyState >= 2')
  await wait('(()=>{const a=new Float32Array(1024);meter.getFloatTimeDomainData(a);return a.some(x=>Math.abs(x)>.001)})()')
  await click('#toggle')
  await wait('audio.paused')
  await input('seek',36)
  await wait('Math.abs(audio.currentTime - 36)<.2 && !audio.seeking')
  await click('#toggle')
  await wait('audio.currentTime>36.1')
  await ev("for(let i=0;i<6;i++) $('next').click()")
  await wait('audio.currentSrc.endsWith("10007.wav") && audio.currentTime>15.1 && !audio.paused')
  await click('#star')
  await shot('play')
  await input('query','1000')
  await input('mode','quick')
  await wait('playing===10008 && audio.currentTime>15',18000)
  await click('#toggle')
  await input('query','10207')
  await click('#library .sound')
  await wait('audio.currentTime>15.1 && audio.currentSrc.endsWith("10207.wav")')
  await click('#toggle')
  console.log('PASS Chromium decoded PCM, skip intro, seek, rapid next, 12 s sample, new track')
  await input('query','')
  await click('#duplicate')
  await click('#body .primary')
  await click('#slots .pick')
  await click('#library [data-id="10207"] .use')
  await click('#append')
  await click('#library [data-id="10001"] .use')
  await click('#slots [data-id="10001"] button[title^="上移"]')
  await click('#slots [data-id="10001"] button[title^="移除"]')
  await click('#undo')
  await click('#playList')
  await wait('audio.currentSrc.endsWith("10207.wav") && !audio.paused')
  await click('#next')
  await wait('playing===list()[1] && !audio.paused')
  await click('#toggle')
  await click('#submit')
  await wait('submitted && submitted.name.includes("副本")')
  const selected = JSON.parse(readFileSync(join(home,'choice.json'),'utf8'))
  assert.deepEqual(selected.tracks.map(t => t.id),[10207,...initial.slice(1,-1),10001,initial.at(-1)])
  await click('#export')
  assert.match(await ev("document.querySelector('#body textarea').value"),/id=10207,title='空寂的回响',ms=101000/)
  await click('#close')
  await ev('window.beforeReload = true')
  await send('Page.reload')
  await wait('!window.beforeReload && document.querySelector("#profile")?.options.length === 2')
  assert.deepEqual(await ev('list()'),selected.tracks.map(t => t.id))
  await ev("$('profile').selectedIndex=0;$('profile').dispatchEvent(new Event('change'))")
  assert.deepEqual(await ev('list()'),initial)
  await click('#filters button:nth-child(6)')
  assert.deepEqual(await ev('visible'),[10007])
  await click('#filters button:first-child')
  await input('query','10001')
  await ev("$('query').focus();$('query').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}))")
  await wait('audio.currentSrc.endsWith("10001.wav") && !audio.paused')
  await send('Input.dispatchKeyEvent',{type:'keyDown',key:' ',code:'Space',windowsVirtualKeyCode:32})
  await send('Input.dispatchKeyEvent',{type:'keyUp',key:' ',code:'Space',windowsVirtualKeyCode:32})
  await wait('audio.paused')
  await input('query','')
  await ev("$('library').scrollTop=5400")
  await click('#star')
  assert.equal(await ev("$('library').scrollTop"),5400)
  await ev("$('library').scrollTop=0")
  for (const [w,h] of [[1024,720],[390,844]]) {
    await size(w,h)
    await shot('layout-' + w)
    assert.equal(await ev('document.documentElement.scrollWidth - document.documentElement.clientWidth'),0)
  }
  assert.deepEqual(errors,[])
  console.log('PASS profile isolation, favorites, replace/add/order/remove/undo, submit, Lua, reload, layouts',out)
} finally {
  ws?.close()
  browser.kill()
  server.close()
}
