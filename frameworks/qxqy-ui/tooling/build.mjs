#!/usr/bin/env node
// frameworks/qxqy-ui/tooling/build.mjs —— 可移植工程构建（模拟器 studio -> save.json + GIA 整合包）
//
// 从 workspace/tetris/qxqy/build.mjs（原版）与 E:/h/tetris-win11/qxqy/build.mjs（重建版）合并移植：
//   · 项目名 / 模块目录 / 输出名 / 模板清单 / 模板 guid 占位符 / 模拟器根 全部参数化（不再写死 tetris）；
//   · 模拟器模块经 paths.mjs 解析（不再 import '/home/h/...' 或 'file:///H:/...'）；
//   · Windows 主块守卫改用 paths.isMain —— 原版 'file://' + process.argv[1] 在 Windows 恒 false，
//     实测主块永不执行：脚本 0.6s 空转却 exit 0（评审 probe_guard.mjs 的"假成功"）；
//   · luac 缺失/编译失败给可读错误；构建后校验 save 字节/mtime/内联 BUILD_TAG/MODULE_FP/GIA 回读，
//     防"Windows 假成功"（写没写成功不靠退出码，靠读数）。
//
// 用法：
//   node frameworks/qxqy-ui/tooling/build.mjs --project <游戏工程目录> [--config <build.config.mjs>]
//   node frameworks/qxqy-ui/tooling/build.mjs --project . --name mygame --modules lua/game
// 配置：--config 指定的 ESM 模块 export default { ... }（字段见 DEFAULT_CONFIG 注释）；不传则用最小默认。
import { readFileSync, writeFileSync, mkdirSync, readdirSync, existsSync, statSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { dirname, join, relative, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { isMain, resolvePaths, cliArg, cliFlag } from './paths.mjs'
import { buildTag, moduleFingerprint, injectBuildStamp } from './buildtag.mjs'

// 最小默认：一个 image 模板 + 服务端容器 n1 当脚本宿主。
// 真实项目用 --config 提供 templates / server.textboxes / guidPlaceholders 等。
export const DEFAULT_CONFIG = {
  projectName: null,            // 缺省 = 工程目录名
  main: 'lua/main.lua',
  moduleDirs: null,             // 缺省自动探测 ['lua/game', 'lua/tetris']（存在者优先）
  fingerprintDirs: ['lua'],     // 模块指纹扫描目录
  output: { save: null, gia: null, metaName: null },   // 缺省 <name>.save.json / device-package/<name>-整合包.gia
  templates: [{ kind: 'image', name: 'cell' }],        // 客户端模板：{kind,name,props?,children?} 或原样 patch {op:...}
  server: { hostId: 'n1', removeIds: [], textboxes: [] },
  guidPlaceholders: {},          // { '__GUID_CELL__': 'cell', ... }
  constants: {},                 // { '__T_CELL__': 1073742105 } 之类非模板常量替换
  expectGuids: {},               // { cell: 1073742105 } 构建后强校验（不一致即失败）
  script: { mainName: null, modulePrefix: null, hostAsset: 'server-control-template' }, // 缺省 mainName=<name>, modulePrefix=<name>_
  stamp: { tagVar: 'BUILD_TAG', fpVar: 'MODULE_FP', nVar: 'MODULE_N' },
  luac: { candidates: ['luac5.3', 'luac53', 'luac'], maxMainLocals: 190 },
}

const PLACEHOLDER_RE = /__GUID_[A-Z0-9_]+__|String\(undefined\)|"undefined"|'undefined'/

function log(...a) { console.log(...a) }

function walkSave(obj, visit) {
  if (Array.isArray(obj)) { for (const v of obj) walkSave(v, visit); return }
  if (!obj || typeof obj !== 'object') return
  visit(obj)
  for (const k of Object.keys(obj)) walkSave(obj[k], visit)
}

function walkFiles(dir, out = []) {
  if (!existsSync(dir)) return out
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, e.name)
    if (e.isDirectory()) walkFiles(full, out)
    else out.push(full)
  }
  return out
}

function findLuac(candidates, envBin) {
  const list = [envBin, ...candidates].filter(Boolean)
  for (const bin of list) {
    const r = spawnSync(bin, ['-v'], { encoding: 'utf8' })
    if (r.status === 0) return bin
  }
  throw new Error('[luac] 找不到 Lua 5.3 编译器（试过: ' + list.join(', ') + '）\n' +
    '  修复：把 lua5.3/luac5.3（Windows 为 lua53.exe/luac53.exe，本机在 E:/tools/lua53）加进 PATH；\n' +
    '  或用环境变量 QXQY_LUAC 指定 luac 可执行文件。真机会拒载无法编译的脚本，这一步不能跳过。')
}

/** Lua 5.3 编译闸门 + main chunk local 上限预警（真机硬限 200；模拟器 Fengari 不执行）。 */
function luacGate(projectRoot, files, { luacBin, maxMainLocals, mainRel }) {
  const bad = []
  for (const rel of files) {
    const r = spawnSync(luacBin, ['-p', join(projectRoot, rel)], { encoding: 'utf8' })
    if (r.status !== 0) bad.push(rel + ': ' + String((r.stderr || r.stdout || '')).trim())
  }
  if (bad.length) throw new Error('LUA COMPILE FAILED（真机会拒载）:\n' + bad.join('\n'))
  let mainLocals = null
  const r = spawnSync(luacBin, ['-p', '-l', '-l', join(projectRoot, mainRel)], { encoding: 'utf8' })
  const m = /(\d+) locals/.exec(r.stdout || '')
  if (m) {
    mainLocals = Number(m[1])
    if (mainLocals > maxMainLocals) {
      throw new Error('MAIN LOCALS TOO CLOSE TO LIMIT: ' + mainLocals + ' > ' + maxMainLocals +
        '（Lua 5.3 硬限 200，真机会报 too many local variables 并拒载整份脚本）')
    }
  }
  return { luacBin, compiled: files.length, mainLocals }
}

/** 应用客户端模板清单（保持声明顺序 = guid 分配顺序，与参考实现逐 guid 一致）。 */
function applyTemplates(patch, s, templates) {
  patch({ op: 'newAsset', assetType: 'client-control-template' })
  for (const t of templates) {
    if (t.op) { patch(t); continue }
    patch({ op: 'addTemplate', kind: t.kind, name: t.name })
    const id = s.get().selectedId
    if (t.children && t.children.length) {
      for (const c of t.children) {
        patch({ op: 'add', parentId: id, kind: c.kind || 'textbox', name: c.name })
        const cid = s.get().selectedId
        for (const [k, v] of Object.entries(c.props || {})) patch({ op: 'set', id: cid, key: k, value: v })
      }
    }
    if (t.props) {
      for (const [k, v] of Object.entries(t.props)) patch({ op: 'set', id, key: k, value: v })
    }
  }
}

/** 应用服务端控件清单（默认橱窗清理 + 预置 textbox）。 */
function applyServer(patch, s, server) {
  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  for (const id of server.removeIds || []) patch({ op: 'remove', id })
  for (const tb of server.textboxes || []) {
    patch({ op: 'add', parentId: server.hostId, kind: 'textbox', name: tb.name })
    const id = s.get().selectedId
    for (const [k, v] of Object.entries(tb.props || {})) patch({ op: 'set', id, key: k, value: v })
  }
}

/** 模板/常量占位符替换 + 残留检测（漏登记的占位符 = 真机文字全灭的同族事故）。 */
function makeSubst(guidPlaceholders, constants, guidByName) {
  const pairs = []
  for (const [ph, name] of Object.entries(guidPlaceholders)) {
    const g = guidByName[name]
    if (!g) throw new Error('占位符 ' + ph + ' 指向模板 ' + name + '，但该模板没有创建成功（检查 --config.templates）')
    pairs.push([ph, String(g)])
  }
  for (const [ph, value] of Object.entries(constants)) pairs.push([ph, String(value)])
  return (text, where) => {
    let out = text
    for (const [ph, value] of pairs) out = out.split(ph).join(value)
    const left = PLACEHOLDER_RE.exec(out)
    if (left) throw new Error('未替换的占位符 ' + left[0] + ' 出现在 ' + where + ' —— 在 --config 的 guidPlaceholders/constants 里登记它')
    return out
  }
}

function resolveModules(projectRoot, config, cliModules) {
  if (cliModules) return cliModules.split(',').map((x) => x.trim()).filter(Boolean)
  if (config.moduleDirs) return config.moduleDirs
  return ['lua/game', 'lua/tetris'].filter((d) => existsSync(join(projectRoot, d)))
}

/** 读配置（ESM 模块，default export 对象；可只写差异字段）。 */
export async function loadConfig(projectRoot, configPath) {
  if (!configPath) return { config: { ...DEFAULT_CONFIG }, source: '(内置最小默认)' }
  // 先按 cwd 解析（从仓库根调用时最自然），再按工程根（工具随工程分发时的用法）
  const cands = [resolve(process.cwd(), configPath), resolve(projectRoot, configPath)]
  const abs = cands.find((p) => existsSync(p))
  if (!abs) throw new Error('[config] 找不到 ' + configPath + '（试过: ' + cands.join(' , ') + '）')
  const mod = await import(pathToFileURL(abs).href + '?v=' + Date.now())
  const cfg = mod.default || mod.config
  if (!cfg || typeof cfg !== 'object') throw new Error('[config] ' + abs + ' 需要 export default { ... }')
  return { config: cfg, source: abs }
}

export async function build(opts) {
  const argv = opts.argv || []
  const P = resolvePaths({ project: opts.project, sim: opts.sim, repo: opts.repo })
  const projectRoot = P.projectRoot
  const simRoot = P.simRoot
  log('[paths] project = ' + projectRoot + '  (' + P.projectSource + ')')
  log('[paths] sim     = ' + simRoot + '  (' + P.simSource + ')')
  log('[paths] repo    = ' + P.repoRoot + '  (' + P.repoSource + ')')
  if (P.distStale) log('[paths] ⚠ dist 落后于 src，gsts CLI 可能是旧编译器（先 npm run build）')

  const { config: userCfg, source: cfgSource } = await loadConfig(projectRoot, opts.config || cliArg(argv, '--config'))
  const cfg = { ...DEFAULT_CONFIG, ...userCfg, output: { ...DEFAULT_CONFIG.output, ...(userCfg.output || {}) },
    server: { ...DEFAULT_CONFIG.server, ...(userCfg.server || {}) },
    script: { ...DEFAULT_CONFIG.script, ...(userCfg.script || {}) },
    stamp: { ...DEFAULT_CONFIG.stamp, ...(userCfg.stamp || {}) },
    luac: { ...DEFAULT_CONFIG.luac, ...(userCfg.luac || {}) } }

  const projectName = cliArg(argv, '--name') || cfg.projectName || projectRoot.replace(/[\\\\/]+$/, '').split(/[\\\\/]/).pop()
  const mainRel = cliArg(argv, '--main') || cfg.main
  const mainAbs = join(projectRoot, mainRel)
  if (!existsSync(mainAbs)) throw new Error('[build] 找不到入口 ' + mainAbs + '（--main 指定；工程根 = ' + projectRoot + '）')
  const moduleDirs = resolveModules(projectRoot, cfg, cliArg(argv, '--modules'))
  const moduleFiles = []
  for (const d of moduleDirs) {
    for (const f of walkFiles(join(projectRoot, d))) if (f.endsWith('.lua')) moduleFiles.push(relative(projectRoot, f).replace(/\\/g, '/'))
  }
  moduleFiles.sort()
  const saveRel = cliArg(argv, '--save') || cfg.output.save || (projectName + '.save.json')
  const giaRel = cliArg(argv, '--gia') || cfg.output.gia || ('device-package/' + projectName + '-整合包.gia')
  const metaName = cfg.output.metaName || projectName
  log('[config] ' + cfgSource)
  log('[config] projectName=' + projectName + '  main=' + mainRel + '  modules=' + (moduleDirs.join(',') || '(none)') + ' (' + moduleFiles.length + ' files)')
  log('[config] save=' + saveRel + '  gia=' + giaRel)

  // ── 1. Lua 5.3 编译闸门（在动 studio 之前失败，不留半成品）──────────────
  const luac = luacGate(projectRoot, [mainRel, ...moduleFiles], {
    luacBin: findLuac(cfg.luac.candidates, process.env.QXQY_LUAC),
    maxMainLocals: cfg.luac.maxMainLocals,
    mainRel,
  })
  log('[luac] ok  ' + luac.compiled + ' files via ' + luac.luacBin +
    (luac.mainLocals != null ? '  main locals=' + luac.mainLocals + '/200' : ''))

  // ── 2. 用模拟器 studio 组装工程 ────────────────────────────────────────
  const sim = await import(P.simImport('studio/index.js'))
  const s = sim.createStudio()
  const rev = () => s.get().version
  const patch = (op) => s.patch({ ...op, expectedRevision: rev() })

  applyTemplates(patch, s, cfg.templates)
  applyServer(patch, s, cfg.server)

  // 模板 guid 真值（客户端资产树）
  patch({ op: 'selectAsset', assetType: 'client-control-template' })
  const tplNodes = s.get().root.children || []
  const guidByName = {}
  for (const t of tplNodes) if (t && t.name) guidByName[t.name] = t.guid
  for (const [name, expected] of Object.entries(cfg.expectGuids || {})) {
    if (guidByName[name] !== expected) {
      throw new Error('[templates] ' + name + ' guid 与配置不一致：实得 ' + guidByName[name] + ' 期望 ' + expected +
        '（模板清单/顺序变了就会重编号；要么改 expectGuids，要么恢复顺序）')
    }
  }
  log('[templates] ' + Object.entries(guidByName).map(([n, g]) => n + '=' + g).join('  '))

  // ── 3. 源码注入：模板 guid 占位符 + 构建戳 ─────────────────────────────
  const subst = makeSubst(cfg.guidPlaceholders || {}, cfg.constants || {}, guidByName)
  const tag = buildTag(projectRoot, { main: mainRel, varName: cfg.stamp.tagVar })
  const fp = moduleFingerprint(projectRoot, { dirs: cfg.fingerprintDirs })
  const mainSrc = injectBuildStamp(subst(readFileSync(mainAbs, 'utf8'), mainRel), {
    tag, fp: fp.fp, count: fp.count,
    varNames: { tag: cfg.stamp.tagVar, fp: cfg.stamp.fpVar, count: cfg.stamp.nVar },
  })
  const moduleSrc = moduleFiles.map((rel) => ({ rel, name: rel.split('/').pop().replace(/\.lua$/, ''), src: subst(readFileSync(join(projectRoot, rel), 'utf8'), rel) }))
  log('[stamp] tag=' + tag + '  fp=' + fp.fp + '  modules=' + fp.count)

  patch({ op: 'selectAsset', assetType: 'server-control-template' })
  patch({
    op: 'addScript', path: mainRel,
    name: cfg.script.mainName || projectName,
    source: mainSrc,
    controlId: cfg.server.hostId,
    controlAsset: cfg.script.hostAsset,
  })
  for (const m of moduleSrc) {
    patch({
      op: 'addScript',
      path: m.rel,
      name: (cfg.script.modulePrefix || (projectName + '_')) + m.name,
      source: m.src,   // 不传 controlId = 未挂载：只注册成 require 模块，不跑生命周期
    })
  }
  log('[scripts] main=' + (cfg.script.mainName || projectName) + '  modules=' + moduleSrc.length)

  // ── 4. 导出 save + GIA ─────────────────────────────────────────────────
  const savePath = join(projectRoot, saveRel)
  const saveBefore = existsSync(savePath) ? statSync(savePath) : null
  const save = s.exportData('save')
  const saveJson = Buffer.from(save.data, 'base64').toString('utf8')
  const saveObj = JSON.parse(saveJson)
  saveObj.meta = Object.assign({}, saveObj.meta, { name: metaName + ' ' + tag })
  const saveText = JSON.stringify(saveObj)
  writeFileSync(savePath, saveText)
  const saveAfter = statSync(savePath)

  mkdirSync(dirname(join(projectRoot, giaRel)), { recursive: true })
  const gia = s.exportData('gia-combined')
  const giaBytes = Buffer.from(gia.data, 'base64')
  const giaPath = join(projectRoot, giaRel)
  writeFileSync(giaPath, giaBytes)

  // ── 5. 成功后验（不信任退出码）：save 字节/mtime + 内联戳 + GIA 回读 ────
  const problems = []
  if (!saveAfter.size) problems.push('save 为空（0 bytes）')
  const mtimeMsg = saveBefore ? (saveBefore.mtimeMs + ' -> ' + saveAfter.mtimeMs) : '(新建)'
  if (saveBefore && saveAfter.mtimeMs <= saveBefore.mtimeMs) {
    problems.push('save mtime 没有前进（' + mtimeMsg + '）—— 写入可能没发生（Windows 假成功的典型形态）')
  }
  const inline = []
  walkSave(saveObj, (o) => {
    if (o.path === mainRel && typeof o.source === 'string') inline.push(o.source)
  })
  if (inline.length !== 1) problems.push('save 里 ' + mainRel + ' 的内联源码条数 = ' + inline.length + '（期望 1）')
  const src = inline[0] || ''
  const stampChecks = [
    [cfg.stamp.tagVar, tag],
    [cfg.stamp.fpVar, fp.fp],
    [cfg.stamp.nVar, String(fp.count)],
  ]
  for (const [v, want] of stampChecks) {
    const m = new RegExp('^' + v + " = '([^']*)'", 'm').exec(src)
    if (!m) problems.push('内联源码缺 ' + v + ' 赋值')
    else if (m[1] !== want) problems.push('内联 ' + v + ' = ' + m[1] + '（期望 ' + want + '）')
  }
  const back = sim.importGia(giaBytes)
  const scriptCount = (back.scripts || []).length
  const templateCount = (back.clientProject?.root?.children || []).length
  if (!giaBytes.length) problems.push('GIA 为空')
  if (scriptCount !== 1 + moduleSrc.length) problems.push('GIA 脚本数 ' + scriptCount + ' != ' + (1 + moduleSrc.length))
  if (templateCount < 1) problems.push('GIA 未解出客户端模板')
  if (problems.length) {
    throw new Error('[verify] 构建产物自检失败:\n  - ' + problems.join('\n  - '))
  }
  const stamp = { tag, fp: fp.fp, modules: fp.count, file: saveRel }
  log('[save] ' + savePath + '  bytes=' + saveAfter.size + '  mtime: ' + mtimeMsg)
  log('[verify] save bytes>0 ok · mtime advanced ok · inline ' + stampChecks.map((x) => x[0]).join('/') + ' ok')
  log('[gia]  ' + giaPath + '  bytes=' + giaBytes.length + '  scripts=' + scriptCount + '  templates=' + templateCount)
  log('[verify] GIA 回读 ok（scripts/templates 与配置一致）')
  log('[build] OK  ' + projectName + '  tag=' + tag + '  fp=' + fp.fp)
  return {
    ok: true, projectRoot, simRoot, projectName, savePath, saveRel, giaPath, giaRel,
    saveBytes: saveAfter.size, saveMtimeMs: saveAfter.mtimeMs, saveBeforeMtimeMs: saveBefore ? saveBefore.mtimeMs : null,
    tag, fp: fp.fp, modules: fp.count, moduleFiles, scripts: scriptCount, templates: templateCount, guids: guidByName,
  }
}

if (isMain(import.meta.url)) {
  const argv = process.argv.slice(2)
  build({ argv, project: cliArg(argv, '--project'), sim: cliArg(argv, '--sim'), repo: cliArg(argv, '--repo'), config: cliArg(argv, '--config') })
    .then((r) => {
      if (cliFlag(argv, '--json')) console.log(JSON.stringify(r, null, 2))
    })
    .catch((err) => {
      console.error('[build] 失败: ' + (err && err.stack ? err.stack : err))
      process.exit(1)
    })
}
