// frameworks/qxqy-ui/tooling/paths.mjs
// 路径单点解析（**唯一硬编码收容所**）：模拟器根 / genshin-ts 仓库根 / 游戏工程根 / LocalLow 存档路径。
//
// 背景（2026-12-02 S2）：原版与重建版 qxqy 工具链里散落 23 处绝对路径
// （/home/h/miliastra-beyond-simulator、file:///H:/...、E:\h\tetris-win11、uid 110170759 ...），
// 在 Win11 上直接 ERR_MODULE_NOT_FOUND 或静默解析到旧树。本模块把这些事实集中到一处：
//
//   模拟器根   QXQY_SIM_ROOT -> H:/@home/h/miliastra-beyond-simulator -> 可读报错
//   仓库根     --repo / GSTS_REPO -> 向上找 src/cli/gsts.ts（框架就在仓库里）-> 工程兄弟目录 -> E:/h/genshin-ts
//             判据：<repo>/dist/src/cli/gsts.js 存在；dist 落后 src 时给警告（跑的是旧编译器）
//   工程根     --project -> QXQY_PROJECT_ROOT -> cwd / 工具目录向上找含 lua/ 的目录（最多 4 层）
//   存档根     GSTS_LOCALLOW_DIR -> %USERPROFILE%/AppData/LocalLow/miHoYo/原神
//   uid        QXQY_UID -> BeyondLocal 下唯一数字目录 -> 可读报错
//   地图路径    mapPaths(mapId) -> { saveLevelDir, mapDir, mapGil, tempGil }
//
// 所有工具脚本只经本模块拿路径；新增路径请加到这里，不要把绝对路径写回业务脚本。
import { existsSync, readdirSync, statSync } from 'node:fs'
import { createRequire } from 'node:module'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

export const TOOLING_DIR = dirname(fileURLToPath(import.meta.url))

// 兜底候选（集中在这里，业务脚本不许再写）：任务书指定 + 现役机器实测值
export const SIM_ROOT_CANDIDATES = [ 'H:/@home/h/miliastra-beyond-simulator' ]
export const REPO_ROOT_CANDIDATES = [ 'E:/h/genshin-ts' ]
export const DEFAULT_UID_FALLBACK = null   // 不猜 uid；探测失败就报错并列出候选

/** 从 argv 读 --name value / --name=value；读不到返回 fallback。 */
export function cliArg(argv, flag, fallback = null) {
  const i = argv.indexOf(flag)
  if (i >= 0 && argv[i + 1] && !argv[i + 1].startsWith('--')) return argv[i + 1]
  const eq = argv.find((a) => a.startsWith(flag + '='))
  return eq ? eq.slice(flag.length + 1) : fallback
}

/** 从 argv 读布尔 flag。 */
export function cliFlag(argv, flag) {
  return argv.includes(flag)
}

function isDir(p) {
  try { return statSync(p).isDirectory() } catch { return false }
}

function triedMessage(label, tried, hint) {
  const lines = tried.map((t) => '  - ' + t)
  return '[' + label + '] 解析失败，试过：' + '\n' + lines.join('\n') + '\n  ' + hint
}

/**
 * 模拟器根：同时校验 studio/index.js（可 import 的判据，不只是目录存在）。
 * 返回 { root, index, source }；失败抛可读错误。
 */
export function resolveSimRoot(explicit = null) {
  const tried = []
  const cands = [explicit, process.env.QXQY_SIM_ROOT, ...SIM_ROOT_CANDIDATES].filter(Boolean)
  for (const c of cands) {
    const root = resolve(c)
    tried.push(root + '  (' + (c === explicit ? '--sim' : c === process.env.QXQY_SIM_ROOT ? 'QXQY_SIM_ROOT' : '默认候选') + ')')
    const index = join(root, 'studio', 'index.js')
    if (existsSync(index)) return { root, index, source: c === explicit ? '--sim' : c === process.env.QXQY_SIM_ROOT ? 'QXQY_SIM_ROOT' : 'default' }
  }
  throw new Error(triedMessage('sim-root', tried,
    '模拟器仓库需含 studio/index.js；用 --sim <dir> 或环境变量 QXQY_SIM_ROOT 指定。'))
}

/** 模拟器内文件 -> 可直接 import 的 file:// URL（跨盘符/空格安全，替代手写 file:///H:/...）。 */
export function simUrl(simRoot, rel) {
  const p = join(simRoot, rel)
  if (!existsSync(p)) throw new Error('[sim] 模拟器内找不到 ' + rel + '（' + p + '）')
  return pathToFileURL(p).href
}

/** 以模拟器目录为基准的 require（@napi-rs/canvas 等依赖只装在模拟器仓库里）。 */
export function simRequire(simRoot, rel = 'studio/host-png.js') {
  const anchor = join(simRoot, rel)
  if (!existsSync(anchor)) throw new Error('[sim] 找不到 ' + anchor + '（用于解析模拟器依赖）')
  return createRequire(anchor)
}

function findUp(start, marker, maxDepth = 6) {
  let cur = resolve(start)
  for (let i = 0; i <= maxDepth; i++) {
    if (existsSync(join(cur, marker))) return cur
    const parent = dirname(cur)
    if (parent === cur) break
    cur = parent
  }
  return null
}

/**
 * genshin-ts 仓库根（内含 dist/src/cli/gsts.js 才算数）。
 * 顺序：--repo / GSTS_REPO -> 从工具目录向上找 src/cli/gsts.ts（框架工具自己就在仓库里）
 *       -> 工程兄弟目录 <project>/../genshin-ts -> REPO_ROOT_CANDIDATES
 * 返回 { root, cli, source, distStale }；distStale=true 表示 dist 落后 src（先 npm run build）。
 */
export function resolveRepoRoot(projectRoot = null, explicit = null) {
  const tried = []
  const env = process.env.GSTS_REPO
  const list = []
  if (explicit) list.push([resolve(explicit), '--repo'])
  if (env) list.push([resolve(env), 'GSTS_REPO'])
  const up = findUp(TOOLING_DIR, 'src/cli/gsts.ts')
  if (up) list.push([up, '工具目录向上查找'])
  if (projectRoot) list.push([resolve(projectRoot, '..', 'genshin-ts'), '工程兄弟目录'])
  for (const c of REPO_ROOT_CANDIDATES) list.push([resolve(c), '默认候选'])

  const seen = new Set()
  for (const [root, source] of list) {
    if (seen.has(root)) continue
    seen.add(root)
    const cli = join(root, 'dist', 'src', 'cli', 'gsts.js')
    tried.push(root + '  (' + source + ')')
    if (existsSync(cli)) {
      let distStale = false
      const src = join(root, 'src', 'cli', 'maps.ts')
      if (existsSync(src)) distStale = statSync(cli).mtimeMs < statSync(src).mtimeMs
      return { root, cli, source, distStale }
    }
  }
  throw new Error(triedMessage('repo-root', tried,
    '需要含 dist/src/cli/gsts.js 的 genshin-ts 仓库；用 --repo <dir> 或环境变量 GSTS_REPO 指定，并确认已 npm run build。'))
}

/** 游戏工程根：含 lua/ 的目录。顺序 --project / QXQY_PROJECT_ROOT -> cwd 向上 -> 工具目录向上（<=4 层）。 */
export function resolveProjectRoot(explicit = null) {
  const tried = []
  const cands = []
  if (explicit) cands.push([resolve(explicit), '--project'])
  if (process.env.QXQY_PROJECT_ROOT) cands.push([resolve(process.env.QXQY_PROJECT_ROOT), 'QXQY_PROJECT_ROOT'])
  cands.push([resolve(process.cwd()), 'cwd 向上'])
  const up = findUp(TOOLING_DIR, 'lua', 4)
  if (up) cands.push([up, '工具目录向上查找'])

  const seen = new Set()
  for (const [root, source] of cands) {
    if (seen.has(root)) continue
    seen.add(root)
    tried.push(root + '  (' + source + ')')
    if (isDir(join(root, 'lua'))) return { root, source }
  }
  throw new Error(triedMessage('project-root', tried,
    '游戏工程根需含 lua/ 目录；用 --project <dir> 或环境变量 QXQY_PROJECT_ROOT 指定。'))
}

/** LocalLow 游戏存档根（.../AppData/LocalLow/miHoYo/原神）。 */
export function resolveLocalLowDir(explicit = null) {
  const tried = []
  const home = process.env.USERPROFILE || process.env.HOME || ''
  const cands = [
    explicit ? [resolve(explicit), '--locallow'] : null,
    process.env.GSTS_LOCALLOW_DIR ? [resolve(process.env.GSTS_LOCALLOW_DIR), 'GSTS_LOCALLOW_DIR'] : null,
    home ? [join(home, 'AppData/LocalLow/miHoYo/原神'), 'USERPROFILE'] : null,
    home ? [join(home, '.local/share/anime-game-launcher/prefix/drive_c/users/h/AppData/LocalLow/miHoYo/原神'), 'wine prefix'] : null,
  ].filter(Boolean)
  for (const [root, source] of cands) {
    tried.push(root + '  (' + source + ')')
    if (isDir(root)) return { root, source }
  }
  throw new Error(triedMessage('locallow', tried,
    '需要 .../AppData/LocalLow/miHoYo/原神；用 --locallow <dir> 或环境变量 GSTS_LOCALLOW_DIR 指定。'))
}

/** 存档账号 uid：env QXQY_UID -> <localLow>/BeyondLocal 下唯一数字目录；多个时列出让你指定。 */
export function resolveUid(localLowDir, explicit = null) {
  if (explicit) return { uid: String(explicit), source: '--uid' }
  if (process.env.QXQY_UID) return { uid: String(process.env.QXQY_UID), source: 'QXQY_UID' }
  const beyond = join(localLowDir, 'BeyondLocal')
  let dirs = []
  try {
    dirs = readdirSync(beyond, { withFileTypes: true })
      .filter((e) => e.isDirectory() && /^\d{6,}$/.test(e.name))
      .map((e) => e.name)
  } catch { /* 下面统一报错 */ }
  if (dirs.length === 1) return { uid: dirs[0], source: 'BeyondLocal 唯一数字目录' }
  throw new Error('[uid] 无法唯一定位存档账号：' + beyond + ' 下候选 = ' + JSON.stringify(dirs) +
    '\n  用 --uid <uid> 或环境变量 QXQY_UID 指定。')
}

/** 真机地图文件路径（Save_Level 目录形态 + 编辑器 Temp 平级目录）。mapId 必须是纯数字。 */
export function mapPaths(mapId, { localLowDir, uid } = {}) {
  const id = String(mapId ?? '')
  if (!/^\d+$/.test(id)) throw new Error('[map] mapId 必须是纯数字，实得 ' + JSON.stringify(mapId))
  const low = localLowDir || resolveLocalLowDir().root
  const who = uid || resolveUid(low).uid
  const beyond = join(low, 'BeyondLocal', who)
  const saveLevelDir = join(beyond, 'Beyond_Local_Save_Level')
  const mapDir = join(saveLevelDir, id)
  return {
    uid: who,
    localLowDir: low,
    beyond,
    saveLevelDir,
    mapDir,
    mapGil: join(mapDir, id + '.gil'),
    flatGil: join(saveLevelDir, id + '.gil'),
    tempGil: join(beyond, 'Temp', id + '.gil'),
  }
}

/** 一站式解析（工具脚本直接拿这个对象）。 */
export function resolvePaths({ project = null, sim = null, repo = null, locallow = null, uid = null } = {}) {
  const simRes = resolveSimRoot(sim)
  const projectRes = resolveProjectRoot(project)
  const repoRes = resolveRepoRoot(projectRes.root, repo)
  const out = {
    simRoot: simRes.root,
    projectRoot: projectRes.root,
    repoRoot: repoRes.root,
    repoCli: repoRes.cli,
    repoSource: repoRes.source,
    simSource: simRes.source,
    projectSource: projectRes.source,
    distStale: repoRes.distStale,
    projectPath: (...rel) => join(projectRes.root, ...rel),
    simPath: (...rel) => join(simRes.root, ...rel),
    repoPath: (...rel) => join(repoRes.root, ...rel),
    simImport: (rel) => simUrl(simRes.root, rel),
    simRequire: (rel) => simRequire(simRes.root, rel),
    localLow: () => resolveLocalLowDir(locallow),
    uid: () => resolveUid(resolveLocalLowDir(locallow).root, uid),
    mapPaths: (mapId) => mapPaths(mapId, { localLowDir: resolveLocalLowDir(locallow).root, uid: resolveUid(resolveLocalLowDir(locallow).root, uid).uid }),
  }
  return out
}

/**
 * 入口判定（Windows 守卫的唯一正确写法）：
 *   旧写法 if (import.meta.url === 'file://' + process.argv[1]) 在 Windows 恒 false
 *   （argv[1] 是 E:\h\...，URL 是 file:///E:/...）⇒ 主块永不执行，脚本 0.6s 空转报成功。
 * 这里先用 pathToFileURL 归一化再比。
 */
export function isMain(metaUrl, argv = process.argv) {
  const entry = argv[1]
  if (!entry) return false
  try { return metaUrl === pathToFileURL(resolve(entry)).href } catch { return false }
}

/** 读 argv 的公共选项（--project/--sim/--repo/--locallow/--uid），供各工具复用。 */
export function commonOptions(argv) {
  return {
    project: cliArg(argv, '--project'),
    sim: cliArg(argv, '--sim'),
    repo: cliArg(argv, '--repo'),
    locallow: cliArg(argv, '--locallow'),
    uid: cliArg(argv, '--uid'),
    json: cliFlag(argv, '--json'),
  }
}
