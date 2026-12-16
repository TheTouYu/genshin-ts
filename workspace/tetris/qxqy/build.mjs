#!/usr/bin/env node
// 从默认工程出发，用 patch op 组装 Tetris 工程，产出 tetris.save.json 与 device-package GIA。
// 用法：node qxqy/build.mjs（Win11：QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node qxqy/build.mjs）
import { readFileSync, writeFileSync, mkdirSync, readdirSync, existsSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { dirname, join, resolve } from 'node:path'
import { buildTag, moduleFingerprint } from './buildtag.mjs'
import { fileURLToPath, pathToFileURL } from 'node:url'
// 2026-12-05：模拟器根支持环境变量覆盖；默认仍是旧 Linux 路径，Win11 传 QXQY_SIMULATOR=H:/@home/h/miliastra-beyond-simulator。
const SIM_ROOT = process.env.QXQY_SIMULATOR || '/home/h/miliastra-beyond-simulator'
const SIM_INDEX = pathToFileURL(`${SIM_ROOT.replace(/\\/g, '/')}/studio/index.js`).href
const { createStudio, importGia } = await import(SIM_INDEX)

const here = dirname(fileURLToPath(import.meta.url))
const root = join(here, '..')

export const T_CELL = 1073742105 // main.lua 里的 T_CELL 常量，构建后核对

export function buildStudio() {
  const s = createStudio()
  const rev = () => s.get().version
  const patch = (op) => s.patch({ ...op, expectedRevision: rev() })

  // 1) 客户端资产：只有 cell 一个模板。
  //    只留一个模板是有意的：模板 guid 在模拟器（authoring）与真机（导入后重编号）不同
  //    （实测 1073742105 vs 1073741849），每多一个模板就多一处导入后校准。
  //    需要"覆盖棋盘"的引导层改成上下横幅（服务端 textbox，按 name 寻址，跨宿主稳定）。
  patch({ op: 'newAsset', assetType: 'client-control-template' })
  patch({ op: 'addTemplate', kind: 'image', name: 'cell' })
  // 手机可点：cursor 区（透明热区）—— 只有 cursor/button 两类控件有 AddCursorEventListener
  // （studio/client/lua-runtime/src/scene.js:64-71 KIND_METHODS），image 没有。
  patch({ op: 'addTemplate', kind: 'cursor', name: 'hit' })
  patch({ op: 'remove', id: 'n1' }) // 默认模板面板，删掉只留 cell/hit

  // 结算层模板（2026-10-24 第三轮）：一个容器 + 6 个子 textbox。
  // 运行时用 game.InstantiateClientUIControl(settleGuid, root) 整棵实例化 ⇒ 这棵实例
  // 天然高于 200 个棋盘格实例，结算面板才能盖在棋盘上（服务端 textbox 永远在下面）。
  // 子控件名用 settle 前缀；真机对应的是地图里已有的「控件模板:客户端控件容器_1」
  // （子控件名是 title/hud/best/hint/botBanner），因此 Lua 侧按【候选名列表】取控件。
  patch({ op: 'addTemplate', kind: 'container', name: 'settle' })
  const settleTpl = s.get().selectedId
  const addSettleText = (name, box) => {
    patch({ op: 'add', parentId: settleTpl, kind: 'textbox', name })
    const id = s.get().selectedId
    for (const [key, value] of Object.entries(box)) patch({ op: 'set', id, key, value })
  }
  const C_WHITE = '#FFE8ECF4'
  const C_RED = '#FFFF4D4D'
  const C_DIM = '#B3D6E8F6'
  // 框高判据 h >= fontSize*1.45+4：44→68、30→48、24→39、22→36、28→45（下面都留了余量）
  addSettleText('settleTitle', { posX: 0, posY: 150, width: 760, height: 80, fontSize: 44,
    text: '游戏结束', fontColor: C_RED, horizontalAlignment: 'Middle', verticalAlignment: 'Middle' })
  addSettleText('settleScore', { posX: 0, posY: 78, width: 760, height: 52, fontSize: 30,
    text: '本局 0 分', fontColor: '#FFFFC24C', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' })
  addSettleText('settleBest', { posX: 0, posY: 26, width: 760, height: 44, fontSize: 24,
    text: '最高 0', fontColor: C_WHITE, horizontalAlignment: 'Middle', verticalAlignment: 'Middle' })
  addSettleText('settleInfo', { posX: 0, posY: -22, width: 760, height: 40, fontSize: 22,
    text: '', fontColor: C_DIM, horizontalAlignment: 'Middle', verticalAlignment: 'Middle' })
  addSettleText('settleExtra', { posX: 0, posY: -62, width: 760, height: 40, fontSize: 22,
    text: '', fontColor: C_DIM, horizontalAlignment: 'Middle', verticalAlignment: 'Middle' })
  addSettleText('settleOpts', { posX: 0, posY: -112, width: 760, height: 48, fontSize: 28,
    text: '[R] 再来一局　　[Q] 结算明细', fontColor: C_WHITE, horizontalAlignment: 'Middle', verticalAlignment: 'Middle' })

  // 单控件模板（第四轮补）：真机上**容器模板不可实例化**（`InstantiateClientUIControl(容器组 guid)` 返回 nil），
  // 所以再准备一个"独立的 textbox 模板"，Lua 里实例化 6 次当结算文字（真机就靠这条）。
  patch({ op: 'addTemplate', kind: 'textbox', name: 'stext' })
  {
    const id = s.get().selectedId
    for (const [key, value] of Object.entries({
      posX: 0, posY: 0, width: 760, height: 48, fontSize: 24, text: '',
      fontColor: C_WHITE, horizontalAlignment: 'Middle', verticalAlignment: 'Middle',
    })) patch({ op: 'set', id, key, value })
  }

  // One reusable native UI animation template. Instances receive their ID in Lua.
  patch({ op: 'addTemplate', kind: 'animation', name: 'pulse' })

  // 2) 服务端资产：清掉默认橱窗，只留容器 n1（脚本宿主 + 所有 UI 控件的父节点）
  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  for (const id of ['n2', 'n3', 'n4', 'n5', 'n6', 'n7', 'n8', 'n9', 'n10', 'n11']) {
    patch({ op: 'remove', id })
  }

  // 3) 服务端控件：左栏（logo/统计/最高分/提示）+ 右栏（NEXT/键位卡）+ 上下横幅
  //    位置只是 authoring 初值，运行时全部由 Lua 的 SetAnchoredPosition/SetSizeDelta 覆盖
  //    （满幅布局按 GetUICanvasSize 算，换设备不用重新导入）。
  const addTextbox = (name, box) => {
    patch({ op: 'add', parentId: 'n1', kind: 'textbox', name })
    const id = s.get().selectedId
    for (const [key, value] of Object.entries(box)) patch({ op: 'set', id, key, value })
    return id
  }
  const C_FONT = '#FFD6E8F6'   // 主文
  const C_ACCENT = '#FF76D6FF' // 强调（操作提示）
  const C_GOLD = '#FFFFC24C'   // 得分/标题
  addTextbox('hud', {
    posX: -410, posY: 125, width: 460, height: 40, fontSize: 20, text: '得分 0　消行 0　等级 1　已填 0',
    horizontalAlignment: 'Middle',
  })
  addTextbox('hudNext', {
    posX: 410, posY: 230, width: 200, height: 40, fontSize: 22, text: '下一个',
    fontColor: C_ACCENT, horizontalAlignment: 'Middle',
  })
  addTextbox('title', {
    posX: -410, posY: 210, width: 420, height: 100, fontSize: 64, text: '',
    fontColor: C_GOLD, horizontalAlignment: 'Middle',
  })
  addTextbox('best', {
    posX: -410, posY: 80, width: 420, height: 36, fontSize: 20, text: '最高 0',
    fontColor: C_FONT, horizontalAlignment: 'Middle',
  })
  addTextbox('hint', {
    posX: -410, posY: -60, width: 420, height: 150, fontSize: 22, text: '',
    fontColor: C_ACCENT, horizontalAlignment: 'Middle',
  })
  addTextbox('keyA', {
    posX: 410, posY: -40, width: 420, height: 38, fontSize: 22, text: '← → 移动　　↑ 旋转',
    fontColor: C_FONT, horizontalAlignment: 'Middle',
  })
  addTextbox('keyB', {
    posX: 410, posY: -80, width: 420, height: 38, fontSize: 22, text: '↓ 落下　　空格 直落',
    fontColor: C_FONT, horizontalAlignment: 'Middle',
  })
  addTextbox('keyC', {
    posX: 410, posY: -120, width: 420, height: 38, fontSize: 22, text: 'R 重开',
    fontColor: C_FONT, horizontalAlignment: 'Middle',
  })
  // 手机按钮标签：textbox + bgColor 当底，点击热区由客户端 cursor 实例覆盖在上面
  const BTN_BG = '#B31A1D26'
  const buttons = [
    ['btnA', '←', -410, -185], ['btnB', '→', -410, -250], ['btnC', '↓', -410, -315],
    ['btnD', '旋转', 410, -185], ['btnE', '直落', 410, -250], ['btnF', '重开', 410, -315],
  ]
  for (const [name, label, x, y] of buttons) {
    addTextbox(name, {
      posX: x, posY: y, width: 150, height: 56, fontSize: 22, text: label,
      fontColor: C_FONT, bgColor: BTN_BG, horizontalAlignment: 'Middle',
      verticalAlignment: 'Middle',
    })
  }
  addTextbox('topBanner', {
    posX: 0, posY: 330, width: 1100, height: 56, fontSize: 34, text: '',
    fontColor: C_GOLD, horizontalAlignment: 'Middle',
  })
  addTextbox('botBanner', {
    posX: 0, posY: -332, width: 1100, height: 44, fontSize: 22, text: '',
    fontColor: C_ACCENT, horizontalAlignment: 'Middle',
  })

  // 4) 脚本挂服务端容器 n1（客户端模板树零脚本）
  // 把本工程实际模板 guid 注入 Lua：模拟器端恒命中，真机端靠候选表 + qxqy/deploy.mjs --calibrate 补
  patch({ op: 'selectAsset', assetType: 'client-control-template' })
  const templates = s.get().root.children || []
  const cellGuid = templates.find((t) => t.name === 'cell')?.guid
  const hitGuid = templates.find((t) => t.name === 'hit')?.guid
  const settleGuid = templates.find((t) => t.name === 'settle')?.guid
  const stextGuid = templates.find((t) => t.name === 'stext')?.guid
  const pulseGuid = templates.find((t) => t.name === 'pulse')?.guid
  if (!cellGuid || !hitGuid || !settleGuid || !stextGuid || !pulseGuid) {
    throw new Error('客户端模板缺少 cell/hit/settle/stext/pulse：' + JSON.stringify(templates.map((t) => t.name)))
  }
  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  // ===== v2.7 ⑨ 多 lua 文件：main.lua 挂 n1，其余模块**不挂载（只建映射）** =====
  // 契约见 docs/research/lua-module-contract.md：
  //  * 官方口径「只有建立了映射的 lua 才打包上传」；未挂载脚本在模拟器里只 registerScriptFile
  //    （可 require、不跑生命周期）；真机侧「未挂载能否 require」是**未验证项**（该文档 ④ U-1）；
  //  * require key = 映射路径去掉 .lua；真机编辑器给 script.path 补 'default_import_file/' 前缀
  //    ⇒ main.lua 的 loadModule 按 4 级候选逐一 pcall，并把每条候选的错误原文打进日志；
  //  * GIA 导出的 file_path 必须带 .lua（codec 会补，这里照样写全）。
  const substGuids = (text) => text
    .replaceAll('__GUID_CELL__', String(cellGuid))
    .replaceAll('__GUID_HIT__', String(hitGuid))
    .replaceAll('__GUID_SETTLE__', String(settleGuid))
    .replaceAll('__GUID_STEXT__', String(stextGuid))
    .replaceAll('__GUID_PULSE__', String(pulseGuid))
  // 🔴 v6.24 构建期闸门（真机文字全灭事故的同族防线）：
  // 上面的 replaceAll 只认得已登记的占位符。**漏一个**（新增 __GUID_FOO__ 没在这里登记）
  // 就会把字面量 "__GUID_FOO__" 原样写进 Lua，而 P.inst 只接受 number ⇒ 候选被**静默跳过**，
  // 症状与本次事故完全一致（真机无字、模拟器靠兜底扫描恰好能跑）。
  // 所以：任何残留占位符 / "undefined" / "nil" 字符串都必须让构建**当场失败**。
  const assertNoPlaceholder = (text, where) => {
    const m = text.match(/__GUID_[A-Z_]+__|String\(undefined\)|"undefined"|'undefined'/)
    if (m) throw new Error(`未替换的模板占位符/${m[0]} 出现在 ${where} —— 检查 build.mjs 的 substGuids 与模板名`)
  }
  // ===== 真机 Lua 5.3 编译闸门（2026-10-30 事故：main chunk 局部变量超 200 上限，
  // 模拟器能跑、真机报 `too many local variables (limit is 200) in main function` 拒载）。
  // 模拟器用 Fengari，不执行这条硬限 ⇒ 必须在构建期用真正的 luac5.3 过一遍。
  {
    const files = ['lua/main.lua', ...readdirSync(join(root, 'lua/tetris'))
      .filter((f) => f.endsWith('.lua')).map((f) => `lua/tetris/${f}`)]
    const bad = []
    for (const f of files) {
      const r = spawnSync('luac5.3', ['-p', f], { cwd: root, encoding: 'utf8' })
      if (r.status !== 0) bad.push(`${f}: ${(r.stderr || r.stdout || '').trim()}`)
    }
    if (bad.length) {
      console.error('LUA COMPILE FAILED::\n' + bad.join('\n'))
      process.exit(1)
    }
    // 局部变量预算：main chunk 的 local 上限是 200（Lua 5.3 硬限，超了真机整份脚本拒载）。
    // 这里读 luac 的汇编统计行 `0+ params, N slots, 1 upvalue, N locals, ...` 做**提前预警**：
    // 超过 190 就报红并中止，别等真机编译失败才发现（模拟器 Fengari 不执行这条限制）。
    {
      const r = spawnSync('luac5.3', ['-p', '-l', '-l', 'lua/main.lua'], { cwd: root, encoding: 'utf8' })
      const m = /(\d+) locals/.exec(r.stdout || '')
      if (m) {
        const n = Number(m[1])
        console.log('main locals   : ' + n + '/200（余量 ' + (200 - n) + '）')
        if (n > 190) {
          console.error('MAIN LOCALS TOO CLOSE TO LIMIT: ' + n + ' > 190（Lua 5.3 硬限 200，'
            + '真机会报 too many local variables 并拒载整份脚本）')
          process.exit(1)
        }
      }
    }
    console.log('lua compile   : ok (' + files.length + ' files, luac5.3)')
  }
  const tag = buildTag(root)
  // v6.34：模块指纹（真机"跑的是哪份代码"的唯一判据）。把 lua/ 下全部 .lua 的源码按路径排序拼起来
  // 取 sha256 前 8 位 ⇒ 任何模块有差异指纹就变，不必逐模块核对。
  // 2026-11-20 实证代价：没有它时，我花 40 分钟在"文件里有没有新字符串 vs 打印锚缺失"之间误判两次。
  const { fp: MODULE_FP, count: MODULE_N } = moduleFingerprint(root)
  const lua = substGuids(readFileSync(join(root, 'lua/main.lua'), 'utf8'))
    // 版本戳构建期注入：`v6.27` → `v6.27 · 11-17 16:2x 1e1eb43`（来源唯一：qxqy/buildtag.mjs）
    .replace(/^BUILD_TAG = '[^']*'/m, `BUILD_TAG = '${tag}'`)
    .replace(/^MODULE_FP = '[^']*'/m, `MODULE_FP = '${MODULE_FP}'`)
    .replace(/^MODULE_N = '\d+'/m, `MODULE_N = '${MODULE_N}'`)
  assertNoPlaceholder(lua, 'lua/main.lua')
  patch({
    op: 'addScript',
    path: 'lua/main.lua',
    name: 'tetris',
    source: lua,
    controlId: 'n1',
    controlAsset: 'server-control-template',
  })
  const moduleDir = join(root, 'lua/tetris')
  const modules = existsSync(moduleDir)
    ? readdirSync(moduleDir).filter((f) => f.endsWith('.lua')).sort()
    : []
  for (const file of modules) {
    const name = file.replace(/\.lua$/u, '')
    patch({
      op: 'addScript',
      path: `lua/tetris/${file}`,
      name: `tetris_${name}`,
      source: (() => {
        const src = substGuids(readFileSync(join(moduleDir, file), 'utf8'))
        assertNoPlaceholder(src, `lua/tetris/${file}`)
        return src
      })(),
      // 不传 controlId = 未挂载：只注册成 require 模块，不跑 OnInit/OnStart
    })
  }
  console.log('lua modules      :', modules.join(', ') || '(none)')

  const snap = s.get()
  const serverRoot = snap.root
  const controls = (() => {
    let n = 0
    const walk = (node) => { n += 1; (node.children || []).forEach(walk) }
    walk(serverRoot)
    return n
  })()
  if (cellGuid !== T_CELL) {
    throw new Error(`模板 guid 与 build.mjs 的 T_CELL 不一致：${cellGuid} !== ${T_CELL}`)
  }
  return { studio: s, controls, templates: templates.length, cellGuid, hitGuid, settleGuid, stextGuid }
}

// Windows 的 argv[1] 是盘符路径（E:\...），旧判据 `file://${argv[1]}` 永不成立 ⇒ 脚本静默不执行。
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  // An isolated review build never overwrites the developer's active Studio save.
  const output = process.argv.find(x=>x.startsWith('--out='))
  if (output === '--out=') throw new Error('missing --out directory')
  const destination = output ? resolve(output.slice(6)) : root
  mkdirSync(destination,{recursive:true})
  const built = buildStudio()
  const s = built.studio
  // 存档：官方 save 格式（importData('json') / createStudio(seed) 都能直接加载）
  const save = s.exportData('save')
  const saveJson = Buffer.from(save.data, 'base64').toString('utf8')
  // 存档自辨识（2026-10-31）：模拟器网页的存档选择器**只显示 meta.name**，不设就一律显示
  // 「未命名存档」——网盘里同时躺着霜华纪/花间茶会/足球等多份存档，接手时分不清哪份是本次构建。
  // 版本号直接取 main.lua 的 BUILD_TAG（唯一来源），别在这里另写一份。
  const BUILD_TAG = buildTag(root)   // 与注入进 main.lua 的是同一个函数、同一时刻
  const saveObj = JSON.parse(saveJson)
  saveObj.meta = Object.assign({}, saveObj.meta, { name: `俄罗斯方块 ${BUILD_TAG}` })
  writeFileSync(join(destination, 'tetris.save.json'), JSON.stringify(saveObj))

  // GIA 整合包
  mkdirSync(join(destination, 'device-package'), { recursive: true })
  const gia = s.exportData('gia-combined')
  const bytes = Buffer.from(gia.data, 'base64')
  const giaPath = join(destination, 'device-package/tetris-整合包.gia')
  writeFileSync(giaPath, bytes)

  // 自查：文件非空 + 能重新 importGia() 解出
  const back = importGia(bytes)
  const scriptCount = back.scripts?.length || 0
  const templateCount = (back.clientProject?.root?.children || []).length
  const serverControls = (() => {
    let n = 0
    const walk = (node) => { n += 1; (node.children || []).forEach(walk) }
    walk(back.project.root)
    return n
  })()

  console.log('save bytes      :', Buffer.byteLength(saveJson))
  console.log('gia bytes       :', bytes.length)
  console.log('gia templates   :', templateCount, 'cell=' + built.cellGuid, 'hit=' + built.hitGuid,
    'settle=' + built.settleGuid, 'stext=' + built.stextGuid)
  console.log('gia scripts     :', scriptCount, (back.scripts || []).map((x) => x.path))
  console.log('gia server nodes:', serverControls)
  console.log('gia combined    :', back.metadata?.combined)
  console.log('gia warnings    :', back.warnings)
  if (!bytes.length) throw new Error('GIA 为空')
  if (templateCount < 1) throw new Error('GIA 未解出客户端模板')
  if (scriptCount < 1) throw new Error('GIA 未解出脚本映射')
}
