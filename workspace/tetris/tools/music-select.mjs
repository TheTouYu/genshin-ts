// node tools/music-select.mjs .scratch/playlist.html [path to game-forge]
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import assert from 'node:assert/strict'
import {Script} from 'node:vm'

const [out,forge=process.env.GAME_FORGE_ROOT||'E:/h/plugins/game-forge']=process.argv.slice(2)
assert(out?.endsWith('.html'),'provide a new .html output path')
const {loadCatalog,toAssetCard}=await import(pathToFileURL(resolve(forge,'qianxing/assets/catalog.mjs')))
const catalog=loadCatalog()
const tracks=[...catalog.assets.values()].filter(t=>t.kind==='bgm').map(toAssetCard)
  .map(({assetId:id,title,duration:seconds,keywords,media,href})=>({id,title,seconds,keywords,song:media.song,href}))
const source=readFileSync(new URL('../lua/tetris/music_catalog.lua',import.meta.url),'utf8')
const current=Array.from(source.matchAll(/^\s*\{\s*id\s*=\s*(\d+),.*\bms\s*=\s*(\d+)/gm),a=>{
  const t=tracks.find(t=>t.id===+a[1])
  assert(t&&Math.round(t.seconds*1000)===+a[2],'unknown track or duration '+a[1])
  return t.id
})
assert(current.length>0&&new Set(current).size===current.length)
assert.equal(new Set(tracks.map(t=>t.id)).size,tracks.length)
for(const t of tracks){
  assert(t.title&&t.seconds>0&&Array.isArray(t.keywords))
  assert.equal(new URL(t.href).origin,'https://tool.xiaomol444.xyz')
  assert.equal(new URL(t.song).origin,'https://music.163.com')
}
const template=readFileSync(new URL('./music-select.html',import.meta.url),'utf8')
const html=template.replace('CURRENT_PLAYLIST',JSON.stringify(current))
  .replace('TRACK_DATA',()=>JSON.stringify(tracks).replaceAll('<','\\u003c'))
new Script(html.split('<script>')[1].split('</script>')[0])
writeFileSync(out,html,{flag:'wx'})
console.log(catalog.release,tracks.length,'tracks, selected',current,out)
