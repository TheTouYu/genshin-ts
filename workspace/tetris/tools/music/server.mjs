import { createServer } from 'node:http'
import { readFileSync, existsSync, mkdirSync, writeFileSync, renameSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { pathToFileURL, fileURLToPath } from 'node:url'
import { scan, serveAudio } from './audio.mjs'
import tracks from './tracks.json' with {type:'json'}

export const local = fileURLToPath(new URL('./local/', import.meta.url))
const catalog = new Map(tracks.map(t => [t.id,t]))
const read = url => readFileSync(url, 'utf8')
const ensure = (condition, message, status = 400) => {
  if (!condition) throw Object.assign(Error(message), {status})
}

export function currentList() {
  const src = read(new URL('../../lua/tetris/music_catalog.lua', import.meta.url))
  const ids = []
  for (const line of src.split(/\r?\n/).map(s => s.trim())) {
    if (!line || line.startsWith('--') || ['return {','}'].includes(line)) continue
    const row = /^\{\s*id\s*=\s*(\d+),\s*title\s*=\s*'([^']+)',\s*ms\s*=\s*(\d+)\s*\},?$/.exec(line)
    const t = row && catalog.get(+row[1])
    ensure(t && t.title === row[2] && t.ms === +row[3] && !ids.includes(t.id), '请核对 music_catalog.lua ' + line)
    ids.push(t.id)
  }
  ensure(ids.length, '当前歌单为空')
  return ids
}

async function keywords(forge = process.env.GAME_FORGE_ROOT || 'E:/h/plugins/game-forge') {
  const path = resolve(forge,'qianxing/assets/catalog.mjs')
  const tags = new Map()
  if (existsSync(path)) {
    try {
      const {loadCatalog} = await import(pathToFileURL(path))
      const lib = loadCatalog().assets
      for (const t of tracks) {
        const b = lib.get('bgm:' + t.id)
        if (b?.title === t.title && b.duration * 1000 === t.ms && Array.isArray(b.keywords))
          tags.set(t.id, b.keywords)
      }
    } catch (e) { console.warn('附加关键词不可用', e.message) }
  }
  return tags
}

function validIds(ids) {
  return Array.isArray(ids) && ids.every(id => catalog.has(id)) && new Set(ids).size === ids.length
}
function normalize({active, profiles, favorites, revision}) {
  ensure(Number.isSafeInteger(revision) && revision >= 0, '版本无效')
  ensure(Array.isArray(profiles) && profiles.length && profiles.some(p => p?.id === active), '请选择方案')
  ensure(validIds(favorites), '收藏编号无效')
  const names = new Set(), ids = new Set()
  profiles = profiles.map(({id,name,tracks}) => {
    ensure(typeof id === 'string' && /^[a-zA-Z0-9_-]{1,64}$/.test(id) && !ids.has(id), '方案编号无效')
    ensure(typeof name === 'string' && name.trim() && name.length <= 48 && !names.has(name.trim()), '方案名称为空或已存在')
    ensure(validIds(tracks), '曲目重复或编号无效')
    ids.add(id)
    names.add(name.trim())
    return {id, name:name.trim(), tracks}
  })
  return {active, profiles, favorites, revision}
}

function snapshot(state) {
  const p = state.profiles.find(p => p.id === state.active)
  ensure(p.tracks.length, '请先加入曲目')
  return {version:1, revision:state.revision, at:new Date().toISOString(), profile:p.id, name:p.name,
    tracks:p.tracks.map(id => {
      const {title,ms} = catalog.get(id)
      return {id,title,ms}
    })}
}
function store(file, value) {
  const tmp = file + '.' + process.pid + '.tmp'
  writeFileSync(tmp, JSON.stringify(value,null,2) + '\n')
  renameSync(tmp, file)
}

const pages = new Map([
  ['/', ['../music-select.html','text/html']],
  ['/app.js', ['./app.js','text/javascript']],
  ['/style.css', ['./style.css','text/css']],
])
export async function createPicker({game, forge, data = local} = {}) {
  const ids = currentList()
  const {streams, packages, issues} = scan(game)
  const tags = await keywords(forge)
  const audio = new Map()
  const library = tracks.map(({id, title, ms, category, wem}) => {
    const s = streams.get(wem)
    if (s && Math.floor(s.duration) * 1000 === ms) audio.set(id,s)
    else if (s) issues.push('时长不符 #' + id)
    return {id, title, ms, category, available:audio.has(id), keywords:tags.get(id) || []}
  })
  const health = {app:'beyd-picker', total:library.length, available:audio.size, packages, issues, tags:tags.size}
  const draft = join(data,'profiles.json'), choice = join(data,'choice.json')
  const load = () => existsSync(draft) ? normalize(JSON.parse(read(draft))) :
    {revision:0, active:'tetris', profiles:[{id:'tetris',name:'方块大战',tracks:ids}], favorites:[]}
  const server = createServer(async (req,res) => {
    const json = (v, status = 200) => {
      res.writeHead(status, {'Content-Type':'application/json; charset=utf-8'})
      res.end(JSON.stringify(v))
    }
    try {
      const origin = 'http://127.0.0.1:' + server.address().port
      ensure(req.headers.host === origin.slice(7) && (!req.headers.origin || req.headers.origin === origin), '仅限本机访问',403)
      res.setHeader('Cache-Control','no-store')
      res.setHeader('Cross-Origin-Resource-Policy','same-origin')
      res.setHeader('Content-Security-Policy',"default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'")
      const url = req.url
      if (req.method === 'GET' || req.method === 'HEAD') {
        if (pages.has(url)) {
          const [path,type] = pages.get(url)
          res.setHeader('Content-Type',type + '; charset=utf-8')
          return res.end(read(new URL(path,import.meta.url)))
        }
        if (url === '/health') return json(health)
        if (url === '/state') return json({health, library, current:currentList(), state:load(),
          submitted:existsSync(choice) ? JSON.parse(read(choice)) : null})
        if (url === '/choice.json' && existsSync(choice)) return json(JSON.parse(read(choice)))
        const id = /^\/music\/(\d+)\.wav$/.exec(url)?.[1]
        if (id && audio.has(+id)) return await serveAudio(req,res,audio.get(+id))
      }
      ensure(req.method === 'POST' && ['/save','/submit'].includes(url), '未找到',404)
      ensure(req.headers['content-type'] === 'application/json', '只接受 JSON',415)
      let raw = ''
      req.setEncoding('utf8')
      for await (const part of req) {
        raw += part
        ensure(raw.length <= 256 * 1024, '数据过大',413)
      }
      let body
      try { body = JSON.parse(raw) } catch { throw Object.assign(Error('JSON 无效'),{status:400}) }
      // Synchronous compare + atomic replacement, no await between reading and writing.
      const state = load()
      ensure(body?.revision === state.revision, '其他页面已保存新版本，请先导出本页修改再刷新',409)
      mkdirSync(data, {recursive:true})
      if (url === '/save') {
        const next = normalize(body)
        next.revision++
        store(draft, next)
        return json({revision:next.revision})
      }
      const submitted = snapshot(state)
      store(choice, submitted)
      return json(submitted)
    } catch (e) {
      if (res.headersSent || res.destroyed) return res.destroy()
      if (!e.status) console.error(e.message)
      json({error:e.status ? e.message : '本机读写失败，请检查终端'}, e.status || 500)
    }
  })
  return {server, health}
}
