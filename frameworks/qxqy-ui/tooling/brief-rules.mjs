// @status: active (2026-12-25; shared intent matching for the CLI and offline maker)
export function readIntent(text) {
  const prompt=String(text??'').trim().normalize('NFC')
  if(!prompt||prompt.length>320||/\p{Cc}/u.test(prompt))
    throw Error('请用一句话说明玩法，最多 320 字。例如「在月夜海港旋转航道点亮灯塔，支持合作与对决」。')
  const name=prompt.match(/《([^》]*)》/)?.[1]
  if((prompt.match(/《|》/g)?.length||0)!==(name===undefined?0:2))
    throw Error('用一对《》指定一个名字，也可以留给游戏自动命名。')
  if(name!==undefined&&!/^[\p{Script=Han}A-Za-z0-9·]{2,7}$/u.test(name))
    throw Error('《》中的游戏名请用 2–7 个汉字、字母、数字或间隔号。')
  const intent=prompt.replace(/《[^》]*》/g,'')
  const flip=/十字翻|邻花|翻灯|翻转.{0,6}(花|灯|邻)|翻面|点花|flip|lights?\s*out/i.test(intent)
  const route=/航道|水管|管道|接通|旋转.{0,5}(路|光|水|轨)|连通|连线|引光|接线|光路|route|pipe/i.test(intent)
  const grove=/林|鹿|森|萤|花园|树屋|forest|grove/i.test(intent)
  const coast=/海|港|潮|灯塔|船|洋|harbo[u]?r|ocean|\bsea\b/i.test(intent)
  if(grove&&coast)throw Error('请选择一种场景，海港或森林。两幅场景融合需要另行设计。')
  if(flip===route || /跑酷|射击|格斗|音游|节奏|卡牌|消除|三消|塔防|赛车|吃鸡|平台跳跃|像素画|实时对战|抽卡|副本|联网匹配|外网|公网|\b3d\b|复刻/i.test(intent))
    throw Error('这句需要单独设计。当前可直接生成旋转连通或十字翻灯。按 game-from-scratch 的一句话流程另做规则与验收，未创建工程。')
  if(/(?:仅(?:限)?|只(?:要|做|能|支持)?)(?:单人|多人|双人|合作|对决)|不要(?:多人|联机|对决|合作)|无联机|跨设备|异机|局域网|远程联机|实时(?:联机|合作)|联机匹配|排行榜|内购|雪山|沙漠|科幻|赛博|末日|太空|城市|沙滩排球/.test(intent))
    throw Error('现有双场景和玩法组合无法满足这句的限制，请在一句话流程扩展素材或模式后再生成。')
  const kind=route?'route':'flip'
  const world=grove?'forest':coast?'sea':flip?'forest':'sea'
  const title=name||(kind==='flip'?(world==='forest'?'萤火森语':'月汐花灯'):(world==='sea'?'潮汐引灯':'林间星路'))
  return {prompt,title,kind,world}
}
export function withVariant({prompt,title,kind,world},key){
  if(!/^[0-9a-f]{64}$/.test(key))throw Error("Invalid variant digest")
  const seed=parseInt(key.slice(0,6),16)%65521
  return {schema:1,prompt,title,world,kind,seed,slug:kind+'-'+key.slice(0,8),
    action:kind==='route'?'顺时针旋转一段航道，让光从起点流到每颗星。':'点花翻转十字范围，在有限步数内点亮全部花灯。',
    modes:['单人','同屏双人','本机 2–8 席轮流合作或对决','中途观战'],
    defaults:['六关','原生图元背景','可关短音效，无配乐','不创建或写入地图']}
}
export function themeSource(brief){
  const {title,world,kind,seed}=brief
  return "-- Project-local theme generated from brief.json\nreturn {title='"+title+"',world='"+world+"',kind='"+kind+"',seed="+seed+",capacity=8}\n"
}
