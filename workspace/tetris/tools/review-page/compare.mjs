import {textZip} from '../../../../frameworks/qxqy-ui/tooling/portable-game.mjs'
const rows=[
  {name:'首屏',q:'第一眼知道要做什么吗？',try:'先遮住说明，让第一次玩的人指出目标和可按的位置，再看第一下有没有改变局面。',
    check:'新存档进入首屏，不讲解。记录第一次有效操作和误触，再看紧凑屏幕。',
    pairs:[['title-pc','native/pc-16-9-first','看人物、标题和开始入口如何分出主次。','棋盘直接可玩。两侧的风景是否抢了第一眼？']]},
  {name:'布局',q:'局面最挤的时候，还找得到下一手吗？',try:'放大两图，分别指认自己的操作区、状态和失败条件。再把画面缩回正常尺寸。',
    check:'重走最密的关卡和双盘。逐端检查目标、文字、可触达范围和预留空间。',
    pairs:[['game','native/mobile-16-9-stage-6','单人正式盘。对照生命、技能、预览和底部操作。','第六关的手机模拟画布。能同时看见剩余步数与两枚粉钻吗？'],
      ['dual','native/pc-16-9-race','对战 AI。自己的生命与对手的生命应当容易区分。','同屏对决。两人轮流操作，注意当前轮到谁。']]},
  {name:'反馈',q:'能看出是谁让谁发生了变化吗？',try:'按顺序看三对图。两边展示各自的关键时刻，时间轴不同。回到试玩页，试一手后连点两次。',
    check:'核对同一玩家的输入前、即时响应、效果与结束，补连点和静音。检查重复消息会不会重播。',
    pairs:[['before','native/pc-16-9-first','送出方即将消行。对方有外露的水。','第一关刚开始。先选定一格，记住初始亮起范围。'],
      ['out','native/pc-16-9-response','消行送冰。对方生命从 1,000 降至 990，送出者还没被冻结。','执行提示的一手。看操作位置与周围的变化。'],
      ['ice','native/pc-16-9-settled','同一端再过 10 帧，送出者的按键结冰。对方仍是 990。','效果收尾。多余的光退去，新的盘面和步数保留下来。']]},
  {name:'决策',q:'换一个条件，你会换一手吗？',try:'到第三关预测按一端后另一端的结果，撤回后换一个选择。能否用一次失手发现下一次的策略？',
    check:'固定种子和动作，仅撤去联动，核对旧解法。另测没有机关的前两关，保留失败与成功路线。',
    pairs:[['before','browser/P1-linked','如果对面这一列的水没被覆盖，送冰可能冻到自己。此时还要消行吗？','第三关双机关。先改变远处的一端，还是先整理眼前？']]},
  {name:'合作',q:'队友的选择对这一局有用吗？',try:'分别观察两端。提出建议的人能改变同伴的判断吗？操作方能无代价地忽略它吗？',
    check:'分别用操作方、等待方验证一手。建议不能抢走回合或消耗步数。再测离开和重进。',
    pairs:[['air','browser/P1-suggestion','两人各控一块，在半空发生结晶，获得 76 点护盾。','同机两窗轮流。等待方可以标记一格，操作方保留最后决定权。']]},
  {name:'观战',q:'旁观者知道局势，也知道自己的权限吗？',try:'先找阵营和当前操作人。中途进房，尝试自己操作，再看一方离开会发生什么。',
    check:'一房多端核对迟到、越权、迁主、参赛方为空与整局结算。按接收者身份查画面。',
    pairs:[['watch','browser/P3-late','多人共同作战。观战者看到六位参赛者，名字是模拟输入。','第三个窗口中途加入，可以旁观，不能改盘面。']]},
  {name:'再来',q:'结局给了重开的理由吗？',try:'一边展示失败，一边展示借提示过关。试着说出下一局准备换的做法，再决定是否愿意重玩。',
    check:'亲自输一局，原地重试。再用提示赢一局，独立拿星。核对清局、分数和第二次操作。',
    pairs:[['settle','native/mobile-16-9-result','生命耗尽后的结算，观察失败归因和原地重开入口。','用提示完成得到一星。独立完成和更少步数留给下一局。']]},
]
const titles={close:'已接近',gap:'还有差距',retest:'要试玩再看','':'仅有观察'}
const canvas={'mobile-16-9':'手机模拟','pc-16-9':'桌面模拟',browser:'本机网页'}
const $=id=>document.getElementById(id)
const select=(b,v)=>b.setAttribute('aria-pressed',String(v))
export function comparison({download,zoom,images,reference,samples}){
  let i=0,g=0,p=0
  const answers=samples.map(()=>rows.map(()=>({verdict:'',note:''})))
  const selected=()=>answers[g][i]
  const collect=()=>answers.flatMap((list,k)=>list.flatMap(({verdict,note},j)=>{
    if(!verdict&&!note.trim())return []
    const {name,q,check,pairs}=rows[j]
    return [{game:samples[k].title,fp:samples[k].fp,topic:name,question:q,choice:titles[verdict],note:note.trim(),
      check,frames:pairs.map(([a,b])=>[reference.manifest[a],reference.manifest[k+'/'+b]])}]
  }))
  function status(){
    for(const b of $('verdicts').children)select(b,b.dataset.verdict===selected().verdict)
    const count=collect().length
    $('judged').textContent='两款共填 '+count+' / '+rows.length*samples.length+' 项'
    $('toTask').disabled=!count
  }
  function refresh(){
    const row=rows[i],s=samples[g]
    $('compareGame').textContent=s.title
    $('question').textContent=row.q
    $('whatToTry').textContent=row.try
    $('why').value=selected().note
    const [a,b,left,right]=row.pairs[p]
    for(const [side,key,text] of [['Left',a,left],['Right',g+'/'+b,right]]){
      const img=$('view'+side),d=reference.manifest[key]
      img.src=images[key]
      img.alt=(side==='Left'?'方块大战':s.title)+' · '+text
      $('source'+side).textContent=canvas[d.canvas]+' · '+d.width+'×'+d.height+' · '+d.fp
      $(side.toLowerCase()+'Label').textContent=text
    }
    for(const [j,b] of [...$('dimensions').children].entries())select(b,i===j)
    for(const [k,b] of [...$('whichGame').children].entries())select(b,g===k)
    $('stages').hidden=row.pairs.length===1
    $('stages').replaceChildren()
    const labels=row.pairs.length===2?['单人','对决']:['动作前','动作后','后续变化']
    if(row.pairs.length>1)row.pairs.forEach((_,id)=>{
      const b=document.createElement('button');b.textContent=labels[id];select(b,p===id)
      b.onclick=()=>{p=id;refresh()}
      $('stages').append(b)
    })
    const ref=reference.manifest[a],to=reference.manifest[g+'/'+b]
    $('benchSource').textContent=(reference.rebuilt?'重建采集':'本轮实测')+'　方块大战 '+ref.tag+' · '+ref.path+'　/　'+s.title+' '+to.tag+' · '+to.path
    status()
  }
  for(const [j,row] of rows.entries()){
    const b=document.createElement('button');b.textContent=row.name
    b.onclick=()=>{i=j;p=0;refresh()}
    $('dimensions').append(b)
  }
  for(const [k,b] of [...$('whichGame').children].entries())b.onclick=()=>{g=k;refresh()}
  for(const b of $('verdicts').children)b.onclick=()=>{selected().verdict=b.dataset.verdict;status()}
  $('why').oninput=()=>{selected().note=$('why').value;status()}
  for(const side of ['Left','Right'])$('big'+side).onclick=()=>zoom($('view'+side))
  $('toTask').onclick=()=>{
    const items=collect()
    if(!items.length)return
    const next=items.find(x=>x.choice===titles.gap)||items.find(x=>x.choice===titles.retest)
    const lines=['# 两款游戏与方块大战 3.0 的对照','',
      '只记录填过的项。原始评语在 observations.json，作为待复核的体验描述。未填项不计通过。','',
      next?'优先核实《'+next.game+'》的「'+next.topic+'」。'+next.check:'本次没有标出差距或待试玩项。先保留原有做法，再核实未观察的场景。','',
      '改动前用原工程和原输入复现。改后核对原问题、一个相邻反例和一条正常路径。记录能推翻判断的条件。另一款同样受益再更新共享做法。','']
    for(const x of items)lines.push('## '+x.game+' · '+x.fp+' · '+x.topic+' · '+x.choice,'',x.question,'',x.check,'',
      ...x.frames.map(([a,b])=>'- '+a.path+' ↔ '+b.path),'')
    download(textZip({'observations.json':JSON.stringify({schema:1,rebuilt:reference.rebuilt,items},null,2)+'\n',
      'NEXT.md':lines.join('\n')}),'next-round.zip')
  }
  return refresh
}
