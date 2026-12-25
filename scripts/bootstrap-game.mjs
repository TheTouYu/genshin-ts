#!/usr/bin/env node
// 新建游戏工程 + 以「目录链接」挂载主仓库技能套件（不复制，主仓库迭代即时生效）。
//
// 用法：
//   node scripts/bootstrap-game.mjs --name my-game [--dir <path>] [--profile 2d|2d-review|min]
//        [--skills a,b,c] [--with-tools] [--no-git] [--force] [--dry-run] [--json]
//        [--template <name>]   # 模板 2d-ui 自带可玩的海港初始关与对应框架源码
//   node scripts/bootstrap-game.mjs --check [--dir <path>]     # 校验链接与锁文件
//   node scripts/bootstrap-game.mjs --relink [--dir <path>]    # 断链/主仓库搬家后重建链接
//
// 设计：技能只在主仓库维护一份；项目里是 junction（Windows）/symlink（POSIX），
//      项目 git 忽略 .agents/skills/，只提交 .agents/skills.lock.json（记录主仓库 HEAD）。
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const HERE = path.dirname(fileURLToPath(import.meta.url))
const REPO = path.dirname(HERE)
const SKILLS_ROOT = path.join(REPO, '.agents', 'skills')

const PROFILES = {
  // 2D 小游戏默认套件：入口 + 资产写回 + 建模 + 节点图（服务端/客户端/读写）+ 校验 + 真机 + UI/模拟器 + 音效
  '2d': [
    'game-from-scratch',
    'genshin-ts-asset-operations',
    'static-gil-model-builder',
    'dsl-nodegraph-development',
    'gil-node-graph-reading',
    'gil-node-graph-editing',
    'client-nodegraph-development',
    'composite-docs-navigator',
    'verify-injection',
    'debug-log-investigator',
    'device-playtest-loop',
    'lua-2d-ui-game-build',
    'qxqy-ui-framework',
    'simulator-2d-route',
    'game-sfx-kit'
  ],
  min: [
    'game-from-scratch',
    'genshin-ts-asset-operations',
    'dsl-nodegraph-development',
    'gil-node-graph-reading',
    'verify-injection',
    'debug-log-investigator'
  ]
}

PROFILES['2d-review'] = [...PROFILES['2d'], 'game-workspace-bootstrap', 'task-retrospective',
  'dsh-session-history', 'skill-creator']
PROFILES.studio = [...PROFILES['2d-review'], 'genshin-ts-project-adapter', 'miliastra-knowledge',
  'image-css-builder', 'image-svg-builder', 'gui-world-state', 'gui-annotation',
  'gui-state-machine', 'gui-text-collect', 'editor-incremental-gia-investigator',
  'diff-capture-cli-builder', 'document-governance', 'task-prompt-builder']
const args = process.argv.slice(2)
const has = (k) => args.includes(k)
const val = (k, d = null) => {
  const i = args.indexOf(k)
  return i >= 0 && args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : d
}

const json = has('--json')
const dry = has('--dry-run')
const force = has('--force')
const noGit = has('--no-git')
const withTools = has('--with-tools')
const withToolchain = has('--with-toolchain')
const profileName = val('--profile', '2d')
const name = val('--name')
const title = val('--title', name)
const setMapId = val('--set-map')
const templateName = val('--template')
const target = val('--dir') || (name ? path.join(path.dirname(REPO), name) : null)

const say = (...a) => { if (!json) console.log(...a) }
const out = (obj) => { if (json) console.log(JSON.stringify(obj, null, 2)) }
const fail = (msg) => { console.error(`bootstrap-game: ${msg}`); process.exit(1) }

const gitEnv = () => {
  const env = { ...process.env }
  delete env.GIT_DIR
  delete env.GIT_WORK_TREE
  delete env.GIT_INDEX_FILE
  return env
}
const gitHead = (repo) => {
  try {
    // 不用 -C <repo>：Windows 上仓库根目录可能被外部进程锁住枚举（WinBtrfs），
    // --git-dir 只读 .git，不 chdir 到工作树。
    return execFileSync('git', ['--git-dir', path.join(repo, '.git'), 'rev-parse', 'HEAD'], {
      env: gitEnv(),
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore']
    }).trim()
  } catch {
    return null
  }
}
const isLink = (p) => {
  try {
    return fs.lstatSync(p).isSymbolicLink()
  } catch {
    return false
  }
}
const linkTarget = (p) => {
  try {
    return fs.realpathSync(p)
  } catch {
    return null
  }
}
const removeLink = (p) => {
  try {
    fs.unlinkSync(p)
  } catch {
    fs.rmdirSync(p)
  }
}

function resolveSkills() {
  const explicit = val('--skills')
  if (explicit) return explicit.split(',').map((s) => s.trim()).filter(Boolean)
  const list = PROFILES[profileName]
  if (!list) fail(`未知 profile: ${profileName}（可用：${Object.keys(PROFILES).join(' / ')}）`)
  return list
}

function readLock(dir) {
  const p = path.join(dir, '.agents', 'skills.lock.json')
  if (!fs.existsSync(p)) return null
  try {
    return JSON.parse(fs.readFileSync(p, 'utf8').replace(/^\uFEFF/, ''))
  } catch {
    return null
  }
}

function check(dir) {
  const lock = readLock(dir)
  if (!lock) fail(`${dir} 不是 bootstrap 工程（缺 .agents/skills.lock.json）`)
  const problems = []
  const head = gitHead(REPO)
  if (lock.mainRepo !== REPO) problems.push(`主仓库搬家：锁里是 ${lock.mainRepo}，当前是 ${REPO}（跑 --relink）`)
  if (head && lock.mainHead && lock.mainHead !== head) {
    problems.push(
      `主仓库 HEAD 变了：锁 ${lock.mainHead.slice(0, 8)} → 当前 ${head.slice(0, 8)}` +
        '（技能内容已随链接更新；要复现就把主仓库 checkout 到锁的 commit）'
    )
  }
  for (const s of lock.skills || []) {
    const p = path.join(dir, '.agents', 'skills', s.name)
    if (!isLink(p)) { problems.push(`${s.name}: 不是链接（可能被复制/删除）`); continue }
    const real = linkTarget(p)
    if (!real || real !== fs.realpathSync(s.target)) problems.push(`${s.name}: 链接目标不符（${real || '断链'}）`)
    if (real && !fs.existsSync(path.join(real, 'SKILL.md'))) problems.push(`${s.name}: 目标里没有 SKILL.md`)
  }
  const linksDir = path.join(dir, '.agents', 'skills')
  if (fs.existsSync(linksDir)) {
    const extra = fs.readdirSync(linksDir).filter((n) => !(lock.skills || []).some((s) => s.name === n))
    if (extra.length) problems.push(`多出未登记的条目：${extra.join(', ')}`)
  }
  out({ ok: problems.length === 0, dir, mainRepo: REPO, mainHead: head, problems })
  if (problems.length) {
    say('FAIL')
    for (const p of problems) say(`  - ${p}`)
    process.exit(1)
  }
  say(`OK  ${dir}  ${(lock.skills || []).length} 个技能链接，主仓库 ${String(head).slice(0, 8)}`)
}

function relink(dir) {
  const lock = readLock(dir)
  if (!lock) fail('没有锁文件，先正常跑一次 bootstrap')
  const skills = lock.skills.map((s) => s.name)
  mkdirs(dir)
  forceLinks = true
  linkSkills(dir, skills)
  writeLock(dir, skills, lock.profile || 'custom')
  say(`relinked ${skills.length} skills → ${dir}`)
}

let forceLinks = force

function mkdirs(dir) {
  for (const d of ['.agents/skills', ...(withToolchain ? [] : ['src']), 'docs', 'tests']) fs.mkdirSync(path.join(dir, d), { recursive: true })
}

function linkSkills(dir, skills) {
  const linksRoot = path.join(dir, '.agents', 'skills')
  if (!dry) fs.mkdirSync(linksRoot, { recursive: true })
  const made = []
  for (const skillName of skills) {
    const src = path.join(SKILLS_ROOT, skillName)
    if (!fs.existsSync(path.join(src, 'SKILL.md'))) fail(`主仓库没有技能 ${skillName}（${src}）`)
    const dst = path.join(linksRoot, skillName)
    if (isLink(dst)) {
      const real = linkTarget(dst)
      if (real === fs.realpathSync(src)) { made.push([skillName, 'kept']); continue }
      if (!forceLinks) fail(`${dst} 已存在且指向 ${real}，用 --force 重链`)
      removeLink(dst)
    } else if (fs.existsSync(dst)) {
      fail(`${dst} 已存在且不是链接（拒绝覆盖真实目录；确认后手动删除）`)
    }
    if (dry) { made.push([skillName, 'would-link']); continue }
    fs.symlinkSync(src, dst, process.platform === 'win32' ? 'junction' : 'dir')
    made.push([skillName, 'linked'])
  }
  return made
}

function writeLock(dir, skills, profile) {
  const lock = {
    schemaVersion: 1,
    mainRepo: REPO,
    mainHead: gitHead(REPO),
    profile,
    createdAt: new Date().toISOString(),
    skills: skills.map((s) => ({ name: s, target: path.join(SKILLS_ROOT, s) }))
  }
  fs.writeFileSync(path.join(dir, '.agents', 'skills.lock.json'), JSON.stringify(lock, null, 2) + '\n', 'utf8')
  return lock
}

function writeProject(dir, projectName) {
  const p = path.join(dir, '.agents', 'project.json')
  const prev = fs.existsSync(p) ? JSON.parse(fs.readFileSync(p, 'utf8')) : null
  const marker = {
    schemaVersion: 1,
    name: projectName,
    mapId: prev?.mapId ?? null,
    createdAt: prev?.createdAt ?? new Date().toISOString()
  }
  fs.writeFileSync(p, JSON.stringify(marker, null, 2) + '\n', 'utf8')
  return marker
}

// ── 骨架模板（--template）────────────────────────────────────────────────
// 模板来源（按顺序）：<repo>/frameworks/qxqy-ui/templates/<name>/、<repo>/templates/<name>/
// 内容由 S3 填充；本函数只负责「找到、校验非空、复制、dry-run 打印计划」。
const TEMPLATE_ROOTS = [
  path.join(REPO, 'frameworks', 'qxqy-ui', 'templates'),
  path.join(REPO, 'templates'),
]

function walkFiles(root) {
  const out = []
  const walk = (dir) => {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, e.name)
      if (e.isDirectory()) walk(full)
      else if (e.isFile()) out.push(full)
    }
  }
  walk(root)
  return out
}

function listTemplates() {
  const list = []
  for (const root of TEMPLATE_ROOTS) {
    if (!fs.existsSync(root)) continue
    for (const e of fs.readdirSync(root, { withFileTypes: true })) {
      // 只把合法模板名算作可用模板（与 --template 的命名校验一致）
      if (e.isDirectory() && /^[a-z0-9][a-z0-9-]*$/.test(e.name) && !list.some((t) => t.name === e.name)) {
        list.push({ name: e.name, dir: path.join(root, e.name) })
      }
    }
  }
  return list
}

function resolveTemplate(name) {
  if (!/^[a-z0-9][a-z0-9-]*$/.test(name)) fail('非法模板名 ' + JSON.stringify(name) + '（小写字母/数字/短横，不允许路径分隔符）')
  const all = listTemplates()
  const hit = all.find((t) => t.name === name)
  if (!hit) {
    fail('找不到模板 ' + name + '；可用模板：' + (all.length ? all.map((t) => t.name).join(' / ') : '(无)'))
  }
  const files = walkFiles(hit.dir)
  if (!files.length) fail('模板 ' + name + ' 是空目录（' + hit.dir + '）；模板至少要有一个文件，否则 bootstrap 后等于没装')
  const sources = new Map(files.map(f => [path.relative(hit.dir, f),f]))
  if (name === '2d-ui') {
    const base = path.join(REPO,'frameworks','qxqy-ui')
    const shared = [
      ...['platform','render','view_layers'].map(n => ['lua/ui/'+n+'.lua','lua/qxqy_ui/'+n+'.lua']),
      ['lua/game/art.lua','art/sea.lua'],
      // Source tools for the maker. The game only bundles components it actually uses.
      ['kit/lesson.lua','lua/qxqy_ui/lesson.lua'],
      ['kit/choice.lua','lua/qxqy_ui/choice.lua'],
      ['kit/verify.lua','tests/lesson_test.lua'],
      ['docs/FIRST-MINUTE.md','templates/first-minute.md'],
    ]
    for (const [dest,rel] of shared) {
      const file = path.join(base,rel), key = path.normalize(dest)
      if (!fs.existsSync(file) || sources.has(key)) fail('模板依赖缺失或重复 ' + key)
      sources.set(key,file)
    }
  }
  return { name, dir: hit.dir, files: [...sources.keys()], sources }
}

function copyTemplate(dir, tpl) {
  const rows = []
  for (const rel of tpl.files) {
    const src = tpl.sources.get(rel)
    const dst = path.join(dir, rel)
    if (fs.existsSync(dst) && !force) { rows.push(['skip', rel]); continue }
    fs.mkdirSync(path.dirname(dst), { recursive: true })
    fs.copyFileSync(src, dst)
    rows.push(['copy', rel])
  }
  return rows
}

function setProjectMap(dir, id) {
  const p = path.join(dir, '.agents', 'project.json')
  if (!fs.existsSync(p)) fail(`${dir} 不是 bootstrap 工程（缺 .agents/project.json）`)
  const marker = JSON.parse(fs.readFileSync(p, 'utf8'))
  marker.mapId = Number(id)
  marker.mapUpdatedAt = new Date().toISOString()
  fs.writeFileSync(p, JSON.stringify(marker, null, 2) + '\n', 'utf8')
  say(`mapId=${marker.mapId} → ${p}`)
}

const AGENTS = (name) => `# ${name} · 工程规则

> 技能是**目录链接**，源在主仓库 \`${REPO}/.agents/skills/\`；本仓库不复制技能。
> 改技能 = 去主仓库改并在主仓库提交；本项目里的改动会**立刻**生效。

## 开工顺序
1. 先读 \`docs/CURRENT.md\`；全新游戏加载 \`game-from-scratch\`，已有游戏按当前任务加载必要技能，不重走创建流程。
${templateName==='2d-ui'?'   首局先读 docs/FIRST-MINUTE.md。用 lua53 kit/verify.lua 验引导与方案对照工具。先交首个主动选择与再遇，再批量扩关。':''}
2. 每阶段按表加载资产 / 节点图 / 真机技能，不凭记忆猜命令；完整输出落文件，单次返回≤6000字符，未变化材料不重复全文读取。
3. 每条写回命令后跟 \`list/inspect\` 回读。模拟器、浏览器与真机按各自证据报告。需要真机交付时继续核对设备实跑。
${profileName==='2d-review'?`4. 收到反馈，在 docs/PLAYTEST.md 记录现象和原始输入。完成一轮用 task-retrospective 复盘，按需用 dsh-session-history 追溯前后轮。先添失败例，修正后重放。跨题材复验有效才用 skill-creator 回灌宿主。宿主路径按 .agents/skills.lock.json 的 mainRepo 解析，见 ${REPO}/frameworks/qxqy-ui/templates/README.md。` : ''}

## 地图所有权（硬规则，2026-12-01 事故）
- 本机试玩无需地图。要交付到地图而尚未登记时，取得用户当轮授权后用 \`gsts maps:create --name "${name}"\` 建**自己的地图**，然后
  \`node ${REPO}/scripts/bootstrap-game.mjs --set-map <id> --dir .\` 登记到 \`.agents/project.json\`。
- **禁止**对 \`project.json\` 里 \`mapId\` 以外的一切地图执行写操作（变量/信号/成就/挂载/脚本注册/注入）。
  别人的地图只能 \`list/inspect\` 只读；要复用素材先复制成自己的地图。
- 每次写地图前先跑：
  \`node ${REPO}/scripts/assert-map-owner.mjs --map-id <id> --dir .\`

## 自检
\`\`\`bash
node ${REPO}/scripts/bootstrap-game.mjs --check --dir .
\`\`\`
断链/主仓库搬家后：\`--relink\`。新增技能时重跑 bootstrap 更新锁文件。

## 红线
- **不要复制技能**（\`cp -r\`）：副本会随主仓库迭代过期，且同一技能出现两份实体
- **不要把 \`.agents/skills/\` 提交进本仓库**（\`.gitignore\` 已排除；只提交 lock）
- 技能只读：要改就改主仓库，改完在本项目重跑 \`--check\` 确认链接仍通
`

const README = (name) => `# ${name}

千星沙箱（Genshin-TS）游戏工程。由 \`scripts/bootstrap-game.mjs\` 生成。

- 技能：\`.agents/skills/\`（目录链接到主仓库；见 \`AGENTS.md\`）
- 自检：\`node ${REPO}/scripts/bootstrap-game.mjs --check --dir .\`
- 开工：先读 \`docs/CURRENT.md\`；新游戏加载 \`game-from-scratch\`，已有游戏按当前任务选技能

## 目录

\`\`\`
${templateName === '2d-ui' ? 'lua/' : withToolchain ? 'game/' : 'src/'}    玩法/客户端 Lua 或 TS 源码${withToolchain ? '（src/ 是共享工具链链接，不放玩法）' : ''}
docs/   设计、规格、复盘
tests/  无头用例
\`\`\`
`

const GITIGNORE = `.agents/skills/
tools/
.scratch/
node_modules/
dist/
*.log
`

const CURRENT = (name) => `# ${name} · 当前入口

> doc-type: R · status: active · updated: ${new Date().toISOString().slice(0, 10)}
> 状态：工程骨架已生成；玩法、地图与游戏行为尚未验证。

- 本页记录当前目标、权威证据、下一步与授权边界；每轮更新，不依赖历史全文。
- 全新项目：加载 game-from-scratch 按阶段推进；已有项目：按任务加载必要技能，不自动建图。
- 地图登记以 ../.agents/project.json 为准；尚无mapId时先请求当轮建图授权，不使用其他项目地图。
- 技能通过目录链接共享。共享工具链目录不放玩法源码。${templateName === '2d-ui' ? '玩法见 lua/game/，客户端入口见 lua/main.lua，项目自测用 lua53 tests/play.lua。' : '启用 --with-toolchain 时，玩法放 game/，否则放 src/。'}
- 自检：node "${REPO}/scripts/bootstrap-game.mjs" --check --dir .
- 修改与写回按对应技能执行；真实写回需当轮授权、候选验证、备份、实际回读及Temp同步。
- 编译/结构/离线测试/真机行为分开报告；≤6000字符/次，日志明细落文件。
- 当前目标：待填写。权威证据：待建立。下一步：确认玩法与验收标准。
`

function main() {
  if (has('--check')) {
    check(path.resolve(val('--dir', process.cwd())))
    return
  }
  if (has('--relink')) {
    relink(path.resolve(val('--dir', process.cwd())))
    return
  }
  if (setMapId) {
    setProjectMap(path.resolve(val('--dir', process.cwd())), setMapId)
    return
  }
  if (!name || !/^[a-z0-9][a-z0-9-]{1,40}$/.test(name)) fail('需要 --name（小写字母/数字/短横，2~41 字符）')
  if (!target) fail('无法推断目标目录，用 --dir 指定')
  const dir = path.resolve(target)
  if (dir === REPO || dir.startsWith(REPO + path.sep)) fail('目标不能放在主仓库内部（会造成技能/构建递归）')
  const skills = resolveSkills()
  // 模板先校验（不存在/空目录在这里就报错，不留下半成品工程）
  const tpl = templateName ? resolveTemplate(templateName) : null

  const steps = []
  let tplRows = null
  if (!dry) mkdirs(dir)
  for (const [n, how] of linkSkills(dir, skills)) steps.push(`${how}  ${n}`)

  if (!dry) {
    for (const [file, content] of [['AGENTS.md', AGENTS(title)], ['README.md', README(title)], ['.gitignore', GITIGNORE], ['docs/CURRENT.md', CURRENT(title)]]) {
      const dest = path.join(dir, file)
      if (!fs.existsSync(dest)) fs.writeFileSync(dest, content, 'utf8')
    }
    if (withToolchain) {
      fs.mkdirSync(path.join(dir, 'game'), {recursive: true})
      // Preserve existing relative compiler imports in extracted games. Never copy the toolchain.
      const links = ['src', 'dist', 'bin', 'types', 'node_modules', 'scripts', 'tools']
      for (const item of links) {
        const source = path.join(REPO, item), dest = path.join(dir, item)
        if (!fs.existsSync(source)) fail(`工具链缺失：${source}`)
        if (fs.existsSync(dest) || isLink(dest)) {
          if (!isLink(dest) || linkTarget(dest) !== fs.realpathSync(source)) fail(`拒绝覆盖：${dest}`)
        } else fs.symlinkSync(source, dest, process.platform === 'win32' ? 'junction' : 'dir')
      }
      const ignore = path.join(dir, '.gitignore')
      const current = fs.readFileSync(ignore, 'utf8')
      const extra = links.map(item => `/${item}/`).filter(line => !current.split(/\r?\n/).includes(line))
      if (extra.length) fs.appendFileSync(ignore, '\n# Shared genshin-ts toolchain\n' + extra.join('\n') + '\n')
      fs.writeFileSync(path.join(dir, '.agents', 'toolchain.json'), JSON.stringify({mainRepo: REPO, links}, null, 2) + '\n')
      for (const file of ['tsconfig.json', 'tsconfig.tsx.json', 'package-lock.json']) {
        const dest = path.join(dir, file)
        if (!fs.existsSync(dest)) fs.copyFileSync(path.join(REPO, file), dest)
      }
    }
    if (withTools) {
      const src = path.join(REPO, 'tools')
      const dst = path.join(dir, 'tools')
      if (!isLink(dst) && !fs.existsSync(dst)) {
        fs.symlinkSync(src, dst, process.platform === 'win32' ? 'junction' : 'dir')
      }
    }
    writeLock(dir, skills, val('--skills') ? 'custom' : profileName)
    writeProject(dir, title)
    // 骨架模板最后复制：已存在的工程文件（AGENTS/README/.gitignore/docs）不覆盖，
    // 除非 --force；模板自己的文件按相对路径落盘。
    if (tpl) tplRows = copyTemplate(dir, tpl)
    if (!noGit) {
      try {
        execFileSync('git', ['init', '-b', 'main'], { cwd: dir, env: gitEnv(), stdio: 'ignore' })
        steps.push('git init -b main')
      } catch (e) {
        steps.push(`git init skipped: ${String(e.message).split('\n')[0]}`)
      }
    }
  }

  if (tpl && dry) tplRows = tpl.files.map((rel) => ['would-copy', rel])
  if (tplRows) {
    for (const [how, rel] of tplRows) steps.push(how + '  ' + rel)
  }
  out({
    ok: true, dir, mainRepo: REPO, profile: val('--skills') ? 'custom' : profileName, skills, links: steps, dryRun: dry,
    template: tpl ? { name: tpl.name, dir: tpl.dir, files: tpl.files.length, rows: tplRows } : null,
  })
  say(`${dry ? 'DRY-RUN' : 'OK'}  ${dir}`)
  say(`  技能 ${skills.length} 个（${val('--skills') ? 'custom' : profileName}）：${skills.join(', ')}`)
  if (tpl) {
    const copied = (tplRows || []).filter(([how]) => how === 'copy').length
    const skipped = (tplRows || []).filter(([how]) => how === 'skip').length
    say(`  模板 ${tpl.name}（${tpl.dir}）：${dry ? '将复制 ' + tpl.files.length + ' 个文件' : '复制 ' + copied + ' 个文件' + (skipped ? '，跳过已存在 ' + skipped + ' 个' : '')}`)
    if (dry) for (const [how, rel] of tplRows) say('    ' + how + '  ' + rel)
    else for (const [how, rel] of tplRows) if (how === 'copy') say('    copy  ' + rel)
  }
  say('  下一步：打开该目录，先读 docs/CURRENT.md；新游戏加载 game-from-scratch；自检 --check')
}

main()
