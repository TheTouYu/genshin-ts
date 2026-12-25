// @status: active (2026-12-25; make local HTML + loopback Node room from Lua)
import {readFileSync,writeFileSync,readdirSync,existsSync} from 'node:fs'
import {join,resolve,dirname} from 'node:path'
import {createRequire} from 'node:module'
import {isMain,resolveSimRoot} from './paths.mjs'
import {moduleFingerprint} from './buildtag.mjs'

export function packWeb(project){
  const dir=resolve(project)
  const sim=resolveSimRoot(process.env.QXQY_SIMULATOR).root
  const dep=createRequire(join(sim,'package.json'))
  const {buildSync}=dep('esbuild')
  const {fp}=moduleFingerprint(dir)
  const read=f=>readFileSync(join(dir,f),'utf8').replace(/^\uFEFF/,'')
  const lua=names=>names.map(n=>'local '+n+'=(function()\n'+read('lua/game/'+n.toLowerCase()+'.lua')+'\nend)()\n').join('')
  const common=lua(['Theme','Rules','Room'])
  const title=read('lua/game/theme.lua').match(/\btitle\s*=\s*'([\p{L}\p{N} ·]{1,12})'/u)?.[1]
  if(!title)throw Error('Expected a simple title in theme.lua')
  const notices=new Map()
  function bundle(entry,platform,define){
    const r=buildSync({entryPoints:[join(dir,'web',entry)],platform,bundle:true,write:false,
      // Only explicit .mjs inputs. Parent tsconfig options (e.g. alwaysStrict)
      // must not change the bytes of an extracted game or alter module lookup.
      tsconfigRaw:'{}',
      metafile:true,nodePaths:[join(sim,'node_modules')],target:'es2022',charset:'utf8',
      logLevel:'silent',minify:true,legalComments:'inline',define})
    for(const key of Object.keys(r.metafile.inputs)){
      const file=resolve(key)
      if(!/[/\\]node_modules[/\\]/.test(file))continue
      let folder=dirname(file)
      while(folder!==dirname(folder)&&!existsSync(join(folder,'package.json')))folder=dirname(folder)
      const pkg=JSON.parse(readFileSync(join(folder,'package.json'),'utf8'))
      if(notices.has(pkg.name))continue
      const license=readdirSync(folder).find(n=>/^licen[cs]e(\.(md|txt))?$/i.test(n))
      if(!license)throw Error('Missing bundled license for '+pkg.name)
      notices.set(pkg.name,pkg.name+' '+pkg.version+'\n'+readFileSync(join(folder,license),'utf8').trim())
    }
    return r.outputFiles[0].text
  }
  const code=bundle('game.mjs','browser',{
    'process.env.FENGARICONF':'""','process':'undefined',
    __GAME_LUA__:JSON.stringify(common+lua(['View','App','Art'])+read('web/client.lua')),
  })
  const server=bundle('host.mjs','node',{__ROOM_LUA__:JSON.stringify(common+read('web/authority.lua'))})
  const notice='/*!\n'+[...notices.values()].join('\n\n').replaceAll('*/','* /')+'\n*/\n'
  const js=(notice+code).replace(/<\/script/gi,'<\\/script')
  const html=read('web/index.html').replaceAll('__TITLE__',title)
    .replace('/*__CLIENT__*/',()=>js).replace('<head>','<head>\n<meta name="lua-fp" content="'+fp+'">')
  writeFileSync(join(dir,'index.html'),html)
  writeFileSync(join(dir,'room.cjs'),notice+server)
  writeFileSync(join(dir,'play-room.cmd'),'@echo off\r\ncd /d "%~dp0"\r\nnode room.cjs --open\r\nif errorlevel 1 pause\r\n')
  console.log('[web]',title,fp,'HTML',Buffer.byteLength(html),'room',Buffer.byteLength(server),[...notices.keys()].join(','))
  return {fp,title,html:join(dir,'index.html'),server:join(dir,'room.cjs')}
}
if(isMain(import.meta.url)){
  if(!process.argv[2])throw Error('node pack-web.mjs <generated project>')
  packWeb(process.argv[2])
}
