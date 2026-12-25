// @status: active (2026-12-25; the small deterministic subset of one-line requests)
import {createHash} from 'node:crypto'
import {resolve,dirname,relative,join,isAbsolute,sep} from 'node:path'
import {lstatSync,realpathSync} from 'node:fs'

export function parseBrief(text) {
  const prompt=String(text??'').trim().normalize('NFC')
  if(!prompt||prompt.length>320||/\p{Cc}/u.test(prompt))
    throw Error('请用一句话说明玩法，最多 320 字。例如「在月夜海港旋转航道点亮灯塔，支持合作与对决」。')
  const name=prompt.match(/《([^》]*)》/)?.[1]
  if(name!==undefined&&!/^[\p{Script=Han}A-Za-z0-9·]{2,7}$/u.test(name))
    throw Error('《》中的游戏名请用 2–7 个汉字、字母、数字或间隔号。')
  const intent=prompt.replace(/《[^》]*》/g,'')
  const flip=/十字翻|邻花|翻灯|翻转.{0,6}(花|灯|邻)|翻面|点花|flip|lights?\s*out/i.test(intent)
  const route=/航道|水管|管道|接通|旋转.{0,5}(路|光|水|轨)|连通|连线|引光|接线|光路|route|pipe/i.test(intent)
  const grove=/林|鹿|森|萤|花园|树屋|forest|grove/i.test(intent)
  const coast=/海|港|潮|灯塔|船|洋|航|harbo[u]?r|ocean|sea\b/i.test(intent)
  if(flip===route || /跑酷|射击|格斗|音游|节奏|卡牌|消除|三消|塔防|赛车|吃鸡|平台跳跃|像素画|实时对战|抽卡|副本|联网匹配|外网|公网|\b3d\b|复刻/i.test(intent))
    throw Error('这句需要单独设计。当前可直接生成旋转连通或十字翻灯。按 game-from-scratch 的一句话流程另做规则与验收，未创建工程。')
  if(/仅限单人|只做单人|不要多人|无联机|雪山|沙漠|科幻|赛博|末日|太空|城市|沙滩排球/.test(intent))
    throw Error('现有双场景和玩法组合无法满足这句的限制，请在一句话流程扩展素材或模式后再生成。')
  const kind=route?'route':'flip'
  const world=grove&&!coast?'forest':coast&&!grove?'sea':flip?'forest':'sea'
  const title=name||(kind==='flip'?(world==='forest'?'萤火森语':'月汐花灯'):(world==='sea'?'潮汐引灯':'林间星路'))
  const key=createHash('sha256').update(prompt).digest('hex')
  const seed=parseInt(key.slice(0,6),16)%65521
  return {schema:1,prompt,title,world,kind,seed,slug:kind+'-'+key.slice(0,8),
    action:route?'顺时针旋转一段航道，让光从起点流到每颗星。':'点花翻转十字范围，在有限步数内点亮全部花灯。',
    modes:['单人','同屏双人','本机 2–8 席轮流合作或对决','中途观战'],
    defaults:['六关','原生图元背景','可关短音效，无配乐','不创建或写入地图']}
}
export function checkTarget(repo,dir) {
  const full=resolve(dir)
  if(lstatSync(full,{throwIfNoEntry:false}))throw Error('目标已经存在，保留原件。请换一个新目录。')
  let parent=dirname(full)
  while(!lstatSync(parent,{throwIfNoEntry:false})&&parent!==dirname(parent))parent=dirname(parent)
  const actual=join(realpathSync(parent),relative(parent,full))
  const rel=relative(realpathSync(repo),actual)
  if(!isAbsolute(rel)&&rel!=='..'&&!rel.startsWith('..'+sep))throw Error('请选择宿主仓库外的新目录，避免技能链接递归。')
  return full
}
export function themeSource(brief){
  const {title,world,kind,seed}=brief
  return "-- Project-local theme generated from brief.json\nreturn {title='"+title+"',world='"+world+"',kind='"+kind+"',seed="+seed+",capacity=8}\n"
}
