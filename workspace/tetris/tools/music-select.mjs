// node tools/music-select.mjs [--open] [--game <path>] [--port 8101] | --choice
import { spawn } from 'node:child_process'
import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { parseArgs } from 'node:util'
import { setTimeout as delay } from 'node:timers/promises'
import { createPicker, local } from './music/server.mjs'

const {values, positionals} = parseArgs({allowPositionals:true, options:{
  open:{type:'boolean'}, choice:{type:'boolean'}, help:{type:'boolean'},
  port:{type:'string',default:'8101'}, game:{type:'string'}, forge:{type:'string'}
}})
const port = Number(values.port)
const url = 'http://127.0.0.1:' + port
if (values.help) {
  console.log('node tools/music-select.mjs [--open] [--port 8101] [--game 游戏目录] [--forge game-forge目录] | --choice')
  process.exit()
}
if (values.choice) {
  const path = join(local, 'choice.json')
  if (!existsSync(path)) { console.error('尚未提交歌单，请在音乐台点「提交选择给 AI」。'); process.exit(1) }
  console.log(readFileSync(path,'utf8').trim())
  process.exit()
}
if (!Number.isInteger(port) || port < 1 || port > 65535) throw Error('端口无效')
const [legacy, forge = values.forge] = positionals
if (legacy && (!legacy.endsWith('.html') || positionals.length > 2)) throw Error('请用 --help 查看参数')
const describe = h => console.log(url, h.available + '/' + h.total + ' 首可播，' + h.packages + ' 个包，' + h.tags + ' 首有关键词', h.issues.join('\n'))

async function probe() {
  try {
    const h = await (await fetch(url + '/health',{signal:AbortSignal.timeout(800)})).json()
    if (h.app === 'beyd-picker') return h
  } catch { /* starting */ }
}
if (values.open || legacy) {
  let health = await probe()
  if (!health) {
    const args = [process.argv[1], '--port', String(port)]
    if (values.game) args.push('--game',values.game)
    if (forge) args.push('--forge',forge)
    const child = spawn(process.execPath, args, {stdio:'ignore',detached:true,windowsHide:true})
    child.unref()
    for (let i = 0; i < 80 && !health; i++) {
      await delay(100)
      health = await probe()
      if (child.exitCode !== null) break
    }
    if (!health) throw Error('音乐台未启动。去掉 --open 前台运行查看原因，或换 --port。')
  } else if (values.game || forge) {
    console.warn('沿用已启动的服务。指定另一套曲库时请使用不同 --port。')
  }
  describe(health)
  if (legacy) {
    writeFileSync(legacy,'<!doctype html><meta charset="utf-8"><title>千星音乐台</title><a href="' + url +
      '">打开本机音乐台</a> · 服务关闭后运行 node tools/music-select.mjs --open --port ' + port +
      '<script>location.replace("' + url + '")</script>',{flag:'wx'})
    console.log('旧参数生成本机入口，试听时需保持服务运行。')
  }
  if (values.open) {
    const [command, ...args] = process.platform === 'win32' ? ['rundll32.exe','url.dll,FileProtocolHandler'] :
      [process.platform === 'darwin' ? 'open' : 'xdg-open']
    spawn(command, [...args,url], {stdio:'ignore',windowsHide:true,detached:true})
      .on('error', () => console.log('请在浏览器打开',url)).unref()
  }
} else {
  const {server,health} = await createPicker({game:values.game,forge})
  server.listen(port,'127.0.0.1', () => describe(health))
}
