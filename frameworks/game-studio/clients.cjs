// @status: active (2026-12-25; local discovery only, no model turn)
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict')
const {spawn,execFileSync}=require('node:child_process')
const dirs=process.argv.slice(2).map(p=>fs.realpathSync.native(p))
const key='game-workspace-bootstrap'
if(!dirs.length)throw Error('node clients.cjs <empty directory> [initialized project ...]')
function check(client,cwd,skills){
  const lock=path.join(cwd,'.agents','skills.lock.json')
  const expected=fs.existsSync(lock)?JSON.parse(fs.readFileSync(lock,'utf8')).skills.map(s=>s.name):[key]
  const missing=expected.filter(n=>!skills.some(s=>s.name===n&&s.enabled!==false))
  assert.deepEqual(missing,[],client+' missing '+missing.join(', '))
  console.log(client,'PASS',expected.length,'required',skills.find(s=>s.name===key)?.source||skills.find(s=>s.name===key)?.scope,cwd)
}
async function dsh(){
  // DSH Desktop ships the filesystem skill provider in Electron's archive.
  const {FileSystemSkillProvider}=require(path.join(process.env.STUDIO_DSH_ROOT,'resources/app.asar/dsh/node_modules/@deepseek-ai/dsh-skill-filesystem/lib/index.js'))
  const ctx={get(){},inject(){},logger(){return {warn(){},info(){},debug(){}}}}
  const provider=new FileSystemSkillProvider(ctx,{signal:new AbortController().signal,invalidate(){}},{})
  try{
    for(const cwd of dirs){
      const r=await provider.list({cwd}),list=r.candidates||r
      check('DSH',cwd,list)
      const body=await provider.get(list.find(c=>c.name===key),{})
      assert.ok(body.content.includes('scripts/start.mjs'))
    }
  }finally{await provider.dispose()}
}
function codex(){
  const app=spawn('codex',['app-server','--listen','stdio://'],{cwd:dirs[0],windowsHide:true,stdio:['pipe','pipe','ignore']})
  const send=m=>app.stdin.write(JSON.stringify({jsonrpc:'2.0',...m})+'\n')
  let done=false
  const deadline=setTimeout(()=>{app.kill();process.exitCode=1},20000)
  app.on('close',()=>{clearTimeout(deadline);if(!done)process.exitCode=1})
  require('node:readline').createInterface({input:app.stdout}).on('line',line=>{
    const m=JSON.parse(line)
    if(m.error)throw Error(m.error.message)
    if(m.id===1){
      send({method:'initialized',params:{}})
      send({id:2,method:'skills/list',params:{cwds:dirs,forceReload:true}})
    }
    if(m.id===2){
      assert.equal(m.result.data.length,dirs.length)
      for(const a of m.result.data)check('Codex',a.cwd,a.skills)
      done=true
      app.stdin.end()
    }
  })
  send({id:1,method:'initialize',params:{clientInfo:{name:'studio_discovery',version:'1.0'},capabilities:{experimentalApi:true}}})
}
if(process.versions.electron)dsh().catch(e=>{console.error(e);process.exitCode=1})
else{
  const root=process.env.STUDIO_DSH_ROOT||path.join(process.env.LOCALAPPDATA,'Programs/DeepSeek Harness')
  execFileSync(path.join(root,'DeepSeek Harness.exe'),['--expose-internals',__filename,...dirs],
    {env:{...process.env,ELECTRON_RUN_AS_NODE:'1',STUDIO_DSH_ROOT:root},windowsHide:true,timeout:15000,stdio:'inherit'})
  codex()
}
