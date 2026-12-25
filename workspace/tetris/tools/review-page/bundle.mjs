// Only text already authorized for the offline maker goes in this archive.
// No recursive file collection, workspace links, user-input traces, logs or saves.
import {writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {portableGame,textZip} from '../../../../frameworks/qxqy-ui/tooling/portable-game.mjs'

const intro=[
  '# 方块大战 3.0 系统复盘与一句话游戏工坊','',
  '请先完整解压。打开 index.html，使用支持本地网页的现代浏览器。不需要联网或账号。','',
  '1. 在「做一局」输入一句话，支持海港或森林、旋转连通或十字翻灯。可先玩四种组合，再输入新句。',
  '2. 「保存定制任务书」可导出当前原句和首局复测方案，供制作代理另做新玩法。「看复盘」有原局对照、完整正文和通用任务书。',
  '3. 「对照 3.0」按七项查看原帧。判断和评语留在页面，导出后会得到下一轮任务和带版本、图片摘要的记录。',
  '4. 「查实测」核对模拟器双画布和三窗口操作。点击「记录一局」可把自己的一次单人试玩转成 Lua 用例，刷新前导出。','',
  '## 直接玩两款游戏','',
  '- tide/index.html 是《潮汐引灯》，接通所有星星。grove/index.html 是《萤火森语》，点亮所有花。',
  '- 首局点格子，H 提示，Z 撤回。右上角可选关、同屏双人或关闭音效。第三关起两枚粉钻会一起变化。',
  '- 同机多人需装好 Node，在单款目录运行 node room.cjs。Windows 可双击 play-room.cmd。按终端提示创建房间、加开一席，停止服务请关闭终端。',
  '- 每款都附 Lua 规则、美术图元、房间程序与测试。网页和房间都从本机运行，不提供公网或千星真机联机。','',
  '## 资料范围','',
  'review/ 保存复盘原文、任务书和复算数据。建议在工坊内阅读，Markdown 中指向原仓库的路径需要相应仓库。离线包不包含宿主工具链、原游戏地图、账号、歌曲、历史聊天或设备日志。',
  'FILES.sha256 列出其余文件的内容摘要。玩家是否看懂、觉得好玩或愿意重开，需要实际观察。','',
].join('\n')
export async function bundle(file,html,notes,stock){
  const entries={'index.html':html,'README.md':intro}
  const put=(dir,files)=>{for(const [k,v] of Object.entries(files))entries[dir+'/'+k]=v}
  put('review',notes)
  const samples=JSON.parse(notes['batches.json']).samples
  for(const [i,key] of ['tide','grove'].entries()){
    const result=await portableGame(stock,samples[i].prompt)
    put(key,result.files)
  }
  entries['FILES.sha256']=Object.keys(entries).sort().map(k=>createHash('sha256').update(entries[k]).digest('hex')+'  '+k+'\n').join('')
  const data=new Uint8Array(await textZip(entries).arrayBuffer())
  writeFileSync(file,data,{flag:'wx'})
  console.log('Portable',file,Object.keys(entries).length,'files',data.length,'bytes')
}
