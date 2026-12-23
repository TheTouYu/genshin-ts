'use strict'
const $ = id => document.getElementById(id)
const audio = $('audio')
const paths = {
  play:'M6 4L20 12 6 20Z', pause:'M6 5H10V19H6Z M14 5H18V19H14Z',
  next:'M5 5L16 12 5 19Z M19 5V19', prev:'M19 5L8 12 19 19Z M5 5V19',
  plus:'M5 12H19 M12 5V19', close:'M6 6L18 18M18 6L6 18',
  up:'M6 14L12 8 18 14', down:'M6 10L12 16 18 10',
  search:'M17 10a7 7 0 1 1-14 0 7 7 0 0 1 14 0 M15 15L21 21',
  undo:'M4 11L10 5 M4 11L10 17 M5 11H15Q21 11 21 18',
  star:'M12 2L15.2 8.4 22 9.4 17 14.3 18.2 21 12 17.8 5.8 21 7 14.3 2 9.4 8.8 8.4Z',
  volume:'M3 9H7L12 5V19L7 15H3Z M16 9Q19 12 16 15 M19 5Q25 12 19 19',
  mute:'M3 9H7L12 5V19L7 15H3Z M16 9L22 15 M16 15L22 9',
  edit:'M4 16L16 4Q18 2 20 4T20 8L8 20 3 21Z M14 6L18 10',
  copy:'M8 8H20V21H8Z M4 16H3V3H15V4',
  keyboard:'M2 5H22V19H2Z M6 9h.5M10 9h.5M14 9h.5M18 9h.5M6 12h.5M10 12h.5M14 12h.5M18 12h.5M8 15H16',
  export:'M12 3V15 M7 10L12 15 17 10 M4 15V20H20V15',
  send:'M3 10L21 3 15 21 11 14Z M11 14L21 3',
}
function icon(name) {
  const ns = 'http://www.w3.org/2000/svg'
  const svg = document.createElementNS(ns,'svg'), path = document.createElementNS(ns,'path')
  for (const [k,v] of Object.entries({viewBox:'0 0 24 24',class:'icon','aria-hidden':'true',stroke:'currentColor',
    'stroke-width':'1.8','stroke-linecap':'round','stroke-linejoin':'round',
    fill:['play','pause','prev','next'].includes(name) ? 'currentColor' : 'none'})) svg.setAttribute(k,v)
  path.setAttribute('d',paths[name])
  svg.append(path)
  return svg
}
for (const n of document.querySelectorAll('[data-icon]')) n.prepend(icon(n.dataset.icon))
function el(tag, value = '', cls = '') {
  const n = document.createElement(tag)
  n.textContent = value
  n.className = cls
  return n
}
function button(label, action, cls = '', symbol, title) {
  const b = el('button',label,cls)
  if (symbol) b.prepend(icon(symbol))
  if (title) { b.title = title; b.setAttribute('aria-label',title) }
  b.onclick = e => { e.stopPropagation(); action() }
  return b
}
const time = seconds => Math.floor(seconds/60) + ':' + String(Math.floor(seconds%60)).padStart(2,'0')
let noticeTimer
function notify(text) {
  $('notice').textContent = text
  $('notice').hidden = false
  clearTimeout(noticeTimer)
  noticeTimer = setTimeout(() => { $('notice').hidden = true },3300)
}
async function api(url, data) {
  const res = await fetch(url, data ? {method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data),keepalive:true} : {})
  const value = await res.json()
  if (!res.ok) throw Error(value.error)
  return value
}

let state, submitted, library, current, byId, filter = '全部', visible = [], target = -1
let playing, fromList = false, quickEnd = Infinity
const profile = () => state.profiles.find(p => p.id === state.active)
const list = () => profile().tracks
const track = id => byId.get(id)
const undo = []
let saving = Promise.resolve(), dirty = 0, failed = false
function save() {
  const draft = structuredClone(state)
  const n = ++dirty
  $('saved').textContent = '保存中…'
  saving = saving.then(async () => {
    try {
      const {revision} = await api('/save',{...draft,revision:state.revision})
      state.revision = revision
      failed = false
      if (dirty === n) {
        $('saved').textContent = '草稿已保存'
        $('saved').className = ''
      }
    } catch (e) {
      failed = true
      $('saved').textContent = '保存失败 · 点此重试'
      $('saved').className = 'error'
      notify(e.message)
    }
  })
}
$('saved').onclick = () => { if (failed) save() }
window.addEventListener('beforeunload',e => {
  if (failed || $('saved').textContent === '保存中…') { e.preventDefault(); e.returnValue = true }
})

function renderSlots() {
  const ids = list()
  $('slots').replaceChildren()
  $('total').textContent = ids.length + ' 首 · ' + time(ids.reduce((sum,id) => sum + track(id).ms,0)/1000)
  $('target').textContent = target < 0 ? '选曲将追加到末尾' : '选曲将替换第 ' + (target+1) + ' 首'
  $('submitted').textContent = submitted ? '上次提交 · ' + submitted.name + ' · ' + submitted.tracks.length + ' 首 · ' + new Date(submitted.at).toLocaleTimeString() :
    '点歌名选替换位置，点左侧序号试听。'
  $('undo').disabled = !undo.length
  $('submit').disabled = $('playList').disabled = $('export').disabled = !ids.length
  ids.forEach((id,i) => {
    const t = track(id), row = el('div','','slot' + (target === i ? ' selected' : ''))
    row.dataset.id = id
    row.onclick = () => selectTarget(i)
    const num = button(String(i+1).padStart(2,'0'),() => play(id,true),'num',null,'试听 ' + t.title)
    const title = button('',row.onclick,'pick',null,'选中 ' + t.title)
    title.append(el('strong',t.title),el('span','#' + id + '　' + time(t.ms/1000)))
    const move = step => edit(arr => { arr.splice(i,1); arr.splice(i+step,0,id) },i+step)
    const up = button('',() => move(-1),'bare','up','上移 ' + t.title)
    const down = button('',() => move(1),'bare','down','下移 ' + t.title)
    up.disabled = !i
    down.disabled = i === ids.length - 1
    row.append(num,title,up,down,button('',() => edit(arr => arr.splice(i,1),-1),'bare','close','移除 ' + t.title))
    $('slots').append(row)
  })
  $('append').classList.toggle('selected',target < 0)
}
$('append').onclick = () => selectTarget(-1)
function selectTarget(i) { target = i; render() }
function edit(fn,index) {
  undo.push({tracks:[...list()],target})
  if (undo.length > 50) undo.shift()
  fn(list())
  selectTarget(index)
  save()
  const slot = index < 0 ? $('slots').lastElementChild : $('slots').children[index]
  if (slot && matchMedia('(min-width:691px)').matches) slot.scrollIntoView({block:'nearest'})
}
function use(id) {
  if (list().includes(id)) return notify('这首已在歌单中，可用左侧箭头调整顺序')
  if (target < 0) edit(arr => arr.push(id), -1)
  else edit(arr => { arr[target] = id },target)
  notify((target < 0 ? '已加入 · ' : '已替换 · ') + track(id).title)
}
$('undo').onclick = () => {
  if (!undo.length) return
  const last = undo.pop()
  profile().tracks = last.tracks
  selectTarget(last.target)
  save()
}
function favorite(id) {
  const fav = state.favorites
  if (fav.includes(id)) fav.splice(fav.indexOf(id),1)
  else fav.push(id)
  renderLibrary()
  save()
}
function renderLibrary() {
  const scroll = $('library').scrollTop
  const fav = state.favorites
  const words = $('query').value.trim().toLowerCase().replaceAll('#','').split(/\s+/)
  const result = library.filter(t => {
    const match = filter === '全部' || filter === t.category || (filter === '收藏' && fav.includes(t.id)) ||
      (filter === '已配置' && current.includes(t.id)) || (filter === '已选' && list().includes(t.id))
    return match && words.every(w => t.corpus.includes(w))
  })
  if ($('sort').value !== 'id') result.sort((a,b) => (a.ms - b.ms) * ($('sort').value === 'short' ? 1 : -1))
  visible = result.map(t => t.id)
  $('count').textContent = '· ' + result.length + ' 首'
  for (const b of $('filters').children) b.classList.toggle('on',b.textContent === filter)
  const fragment = document.createDocumentFragment()
  for (const t of result) {
    const {id,title,ms,category,keywords,available} = t
    const row = el('div','','row')
    row.dataset.id = id
    row.onclick = () => play(id,false)
    const sound = button('',row.onclick,'bare sound','play','试听 ' + title)
    const desc = el('div','','track'), meta = el('div',category + '　#' + id,'meta')
    if (current.includes(id)) meta.append(el('em','已配置'))
    desc.append(el('strong',title),meta)
    const hints = el('div','','hints')
    hints.title = keywords.join(' · ')
    for (const k of keywords.slice(0,3)) hints.append(el('span',k))
    const star = button('',() => favorite(id),'bare' + (fav.includes(id) ? ' fav' : ''),'star','收藏 ' + title)
    const chosen = list().indexOf(id)
    const useBtn = button(chosen >= 0 ? '已选 ' + (chosen+1) : target < 0 ? '＋ 加入' : '用这个',() => use(id),'use')
    useBtn.disabled = chosen >= 0
    if (!available) { sound.disabled = true; meta.textContent = '#' + id + ' · 本机缺曲' }
    row.append(sound,desc,hints,el('time',time(ms/1000)),star,useBtn)
    fragment.append(row)
  }
  if (!result.length) fragment.append(el('p',filter === '收藏' && !fav.length ? '点曲目旁的星标，把候选配乐放到这里。' : '没有匹配的曲目，试试其他关键词或分类。','empty'))
  $('library').replaceChildren(fragment)
  $('library').scrollTop = scroll
  paintPlayer()
}
function render() { renderSlots(); renderLibrary() }
function profiles() {
  $('profile').replaceChildren(...state.profiles.map(p => new Option(p.name,p.id)))
  $('profile').value = state.active
}
function switchProfile(id) {
  state.active = id
  undo.length = 0
  if (fromList) audio.pause()
  fromList = false
  profiles()
  selectTarget(-1)
  save()
}
$('profile').onchange = e => switchProfile(e.target.value)
function dialog(title, ...content) {
  $('heading').textContent = title
  $('body').replaceChildren(...content)
  $('dialog').showModal()
}
$('close').onclick = () => $('dialog').close()
function namePlan(action) {
  const input = el('input'), warning = el('p','','error')
  input.maxLength = 48
  input.placeholder = '如：大厅 · 轻快版'
  input.value = action === '复制' ? profile().name + ' 副本' : action === '新建' ? '' : profile().name
  const commit = () => {
    const name = input.value.trim()
    if (!name || state.profiles.some(p => p.name === name && !(action === '重命名' && p === profile()))) {
      warning.textContent = '请填入一个未使用的名称'
      return
    }
    if (action === '重命名') { profile().name = name; profiles(); save() }
    else {
      const id = crypto.randomUUID()
      state.profiles.push({id, name, tracks:action === '新建' ? [] : [...list()]})
      switchProfile(id)
    }
    $('dialog').close()
  }
  input.onkeydown = e => { if (e.key === 'Enter' && !e.isComposing) commit() }
  dialog(action + '歌单方案',input,warning,button('确定',commit,'primary'))
  input.select()
}
$('create').onclick = () => namePlan('新建')
$('duplicate').onclick = () => namePlan('复制')
$('rename').onclick = () => namePlan('重命名')
$('submit').onclick = async () => {
  const pending = dirty
  await saving
  if (failed || dirty !== pending) return notify('请等当前草稿保存后再提交')
  try {
    submitted = await api('/submit',{revision:state.revision})
    renderSlots()
    paintPlayer()
    notify('已提交「' + submitted.name + '」' + submitted.tracks.length + ' 首 · AI 可从本机读取')
  } catch (e) { notify(e.message) }
}
$('export').onclick = () => {
  const output = el('textarea')
  output.readOnly = true
  const tracks = list().map(id => { const {title,ms} = track(id); return {id,title,ms} })
  const data = {
    Lua:"return {\n" + tracks.map(t => "  {id=" + t.id + ",title='" + t.title + "',ms=" + t.ms + "},").join('\n') + "\n}\n",
    JSON:JSON.stringify({profile:state.active,name:profile().name,tracks},null,2),
    清单:tracks.map((t,i) => (i+1) + '. ' + t.title + '  #' + t.id).join('\n')
  }
  const formats = el('div','','line'), actions = el('div','','line')
  let format
  const select = key => {
    format = key
    output.value = data[key]
    for (const b of formats.children) b.classList.toggle('primary', b.textContent === key)
  }
  for (const key of Object.keys(data)) formats.append(button(key, () => select(key)))
  actions.append(button('下载', () => {
    const link = el('a')
    link.href = URL.createObjectURL(new Blob([output.value],{type:'text/plain;charset=utf-8'}))
    link.download = 'music_catalog.' + ({Lua:'lua',JSON:'json',清单:'txt'})[format]
    link.click()
    setTimeout(() => URL.revokeObjectURL(link.href),1000)
  }),button('复制', async () => {
    try { await navigator.clipboard.writeText(output.value); $('dialog').close(); notify('已复制 ' + format) }
    catch { output.select() }
  },'primary'))
  select('Lua')
  dialog('导出 · ' + profile().name,formats,output,actions)
}
$('help').onclick = () => dialog('试听与选曲',el('p',
  '点曲名试听，点星标收藏。选中左侧位置，再点「用这个」替换。选「追加到末尾」可连续加歌。\n\n' +
  '/ 搜索　回车播放首条　空格暂停或继续\n↑ ↓ 切歌　← → 快退或快进 5 秒\nF 收藏　Enter 采用当前曲目　Ctrl + Z 撤销选曲\n\n' +
  '「快听 12 秒」连续试听筛选结果。左侧「顺序试听」只播放歌单。切换起点可直接听中段。\n\n' +
  '修改自动保存到本机。「提交选择给 AI」单独保存当前歌单，确认后再接入游戏。'))

function paintPlayer() {
  const live = !audio.paused
  $('toggle').replaceChildren(icon(live ? 'pause' : 'play'))
  $('star').disabled = !playing
  $('star').classList.toggle('fav',state.favorites.includes(playing))
  for (const row of document.querySelectorAll('.row.active,.slot.active')) {
    row.classList.remove('active')
    row.querySelector('.sound')?.replaceChildren(icon('play'))
  }
  if (!playing) return
  for (const row of document.querySelectorAll('[data-id="' + playing + '"]')) {
    row.classList.add('active')
    row.querySelector('.sound')?.replaceChildren(icon(live ? 'pause' : 'play'))
  }
  $('nowTitle').textContent = track(playing).title
  $('nowInfo').textContent = (fromList ? '歌单' : '曲库') + ' · #' + playing + ' · ' + (live ? '播放中' : '已暂停')
}
function tick() {
  const duration = audio.duration || (playing ? track(playing).ms/1000 : 0)
  $('seek').max = duration || 1
  $('seek').value = audio.currentTime
  $('elapsed').textContent = time(audio.currentTime)
  $('duration').textContent = time(duration)
  if ($('mode').value === 'quick' && !audio.paused && audio.currentTime >= quickEnd) advance(1)
}
function seek(seconds) {
  audio.currentTime = Math.max(0,Math.min(seconds,audio.duration || track(playing).ms/1000))
  quickEnd = audio.currentTime + 12
  tick()
}
function cue() {
  if (!playing) return
  const seconds = track(playing).ms / 1000
  const offset = $('start').value === 'mid' ? seconds / 2 : Number($('start').value)
  seek(Math.min(offset,Math.max(0,seconds-12)))
}
function resume() {
  audio.play().catch(e => { if (e.name !== 'AbortError') notify('播放失败，请检查本机曲库和服务连接') })
}
function play(id, songList, restart = false) {
  if (!id || !track(id).available) return notify('本机没有可播放的对应音频，请检查游戏目录')
  const same = id === playing && songList === fromList
  fromList = songList
  if (same && !restart && !audio.ended && !audio.error) return audio.paused ? resume() : audio.pause()
  playing = id
  audio.pause()
  audio.src = '/music/' + id + '.wav'
  cue()
  resume()
  paintPlayer()
}
function advance(step) {
  const queue = (fromList ? list() : visible).filter(id => track(id).available)
  if (!queue.length) { audio.pause(); return notify('当前列表没有可试听的曲目') }
  let i = queue.indexOf(playing)
  if (i < 0) i = step < 0 ? 0 : -1
  play(queue[(i + step + queue.length) % queue.length], fromList, true)
  document.querySelector(fromList ? '.slot.active' : '.row.active')?.scrollIntoView({block:'nearest'})
}
audio.onplay = audio.onpause = paintPlayer
audio.ontimeupdate = audio.onloadedmetadata = tick
audio.onended = () => {
  const mode = $('mode').value
  if (mode === 'loop') play(playing,fromList,true)
  else if (mode !== 'once') advance(1)
}
audio.onerror = () => { paintPlayer(); notify('无法读取本机音频，请检查音乐包和服务连接') }
$('toggle').onclick = () => playing ? play(playing,fromList) : advance(1)
$('prev').onclick = () => advance(-1)
$('next').onclick = () => advance(1)
$('playList').onclick = () => play(list().find(id => track(id).available),true,true)
$('star').onclick = () => favorite(playing)
$('seek').oninput = e => { if (playing) seek(+e.target.value) }
function preferences() {
  const stored = key => { try { return localStorage.getItem('music.' + key) } catch { return null } }
  for (const key of ['volume','mode','start']) {
    const n = $(key), old = stored(key)
    if (old && (key === 'volume' || [...n.options].some(o => o.value === old))) n.value = old
    n.oninput = () => {
      try { localStorage.setItem('music.' + key,n.value) } catch { /* session only */ }
      if (key === 'volume') { audio.muted = false; volume() }
      if (key === 'start') cue()
      if (key === 'mode') quickEnd = audio.currentTime + 12
    }
  }
  volume()
}
function volume() {
  const level = audio.muted ? 0 : +$('volume').value
  audio.volume = level / 100
  $('level').textContent = level + '%'
  $('mute').replaceChildren(icon(level ? 'volume' : 'mute'))
}
$('mute').onclick = () => { audio.muted = !audio.muted; volume() }

function search() {
  $('library').scrollTop = 0
  renderLibrary()
}
$('query').oninput = $('sort').onchange = search
// Return keyboard control to the player after a pointer adjustment.
for (const n of document.querySelectorAll('select, input[type=range]')) {
  n.addEventListener('change', () => { if (!n.matches(':focus-visible') || n.tagName === 'SELECT') n.blur() })
}
document.addEventListener('mousedown', e => {
  if (e.button === 0 && !$('dialog').open && e.target.closest('button')) {
    document.activeElement.blur()
    e.preventDefault()
  }
})
document.addEventListener('keydown', e => {
  if (!state || e.isComposing || $('dialog').open) return
  if (e.target === $('query')) {
    if (e.key === 'Enter' && visible.length) { e.target.blur(); play(visible[0],false,true) }
    if (e.key === 'Escape') { e.target.value = ''; search(); e.target.blur() }
    return
  }
  if (e.target.matches('select,input') || e.altKey) return
  if (e.target.matches('button:focus-visible') && [' ','Enter'].includes(e.key)) return
  const actions = {
    '/':() => $('query').focus(), ' ':() => $('toggle').click(),
    arrowup:() => advance(-1), arrowdown:() => advance(1),
    arrowleft:() => playing && seek(audio.currentTime-5), arrowright:() => playing && seek(audio.currentTime+5),
    enter:() => playing && use(playing), f:() => playing && favorite(playing)
  }
  const action = e.ctrlKey || e.metaKey ? e.key === 'z' && (() => $('undo').click()) : actions[e.key.toLowerCase()]
  if (action) { e.preventDefault(); action() }
})
async function init() {
  const data = await api('/state')
  ;({state,submitted,library,current} = data)
  byId = new Map(library.map(t => [t.id,t]))
  for (const t of library) t.corpus = [t.title,t.id,t.category,...t.keywords].join(' ').toLowerCase()
  const {available,total,issues,packages} = data.health
  $('source').textContent = '本机曲库 · ' + available + (available === total ? '' : '/' + total) + ' 首'
  $('source').title = packages + ' 个音乐包 · 只读' + issues.join(' ')
  if (available !== total) {
    $('source').className = 'error'
    notify(issues[0] || '部分曲目在本机不可用')
  }
  $('saved').textContent = state.revision ? '已载入草稿' : '已载入游戏歌单'
  for (const name of ['全部','探索','战斗','任务','其他','收藏','已选','已配置']) {
    $('filters').append(button(name,() => {filter = name; search()},'',name === '收藏' ? 'star' : null))
  }
  preferences()
  profiles()
  render()
}
init().catch(e => { $('source').textContent = '载入失败 · ' + e.message; $('source').className = 'error' })
