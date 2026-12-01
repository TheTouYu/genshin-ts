// frameworks/qxqy-ui/tooling/buildtag.mjs —— 版本戳与模块指纹的**唯一来源**
//
// 从参考实现 qxqy/buildtag.mjs 移植（2026-12-02），参数化：工程根 / main 路径 / 模块扫描目录。
// 规则保持不变：
//   · main.lua 只写人手维护的语义版本（如 v7.0），日期与 commit 由构建期注入；
//   · 两个脚本读同一个函数 => 存档名（meta.name）与游戏内戳不会分叉；
//   · 模块指纹 = lua/ 下全部 .lua 按路径排序后 sha256 前 8 位（"跑的是哪份代码"的唯一判据）。
import { spawnSync } from 'node:child_process'
import { readFileSync, readdirSync } from 'node:fs'
import { createHash } from 'node:crypto'
import { join } from 'node:path'

/** 取语义版本（main 的 BUILD_TAG 原文，去掉可能存在的 ' · …' 尾巴）。 */
export function humanVersion(projectRoot, { main = 'lua/main.lua', varName = 'BUILD_TAG' } = {}) {
  const src = readFileSync(join(projectRoot, main), 'utf8')
  const re = new RegExp('^' + varName + " = '([^']*)'", 'm')
  const m = re.exec(src)
  const raw = (m && m[1]) || 'dev'
  return raw.split(' · ')[0] || 'dev'
}

/** 'v7.0 · 12-02 04:13 3844eda'；不在 git 仓里时退回人手版本（前缀 dev- 仍暴露真实构建）。 */
export function buildTag(projectRoot, opts = {}) {
  const human = humanVersion(projectRoot, opts)
  const r = spawnSync('git', ['log', '-1', '--format=%cd|%h', '--date=format:%m-%d %H:%M'],
    { cwd: projectRoot, encoding: 'utf8' })
  if (r.status !== 0) return human
  const [date, sha] = String(r.stdout || '').trim().split('|')
  if (!date || !sha) return human
  return human + ' · ' + date + ' ' + sha
}

/**
 * 模块指纹：dirs 下全部 .lua 按相对工程根路径排序后 sha256 前 8 位。
 * count = 参与指纹的文件数（真机日志 modules=NN 用它核对打包范围）。
 */
export function moduleFingerprint(projectRoot, { dirs = ['lua'] } = {}) {
  const files = []
  const walk = (dir) => {
    for (const e of readdirSync(dir, { withFileTypes: true })) {
      const full = join(dir, e.name)
      if (e.isDirectory()) walk(full)
      else if (e.name.endsWith('.lua')) files.push(full)
    }
  }
  for (const d of dirs) {
    const abs = join(projectRoot, d)
    try { walk(abs) } catch { /* 目录不存在：等价于 0 文件，交给上层判空 */ }
  }
  files.sort()
  const h = createHash('sha256')
  for (const f of files) {
    h.update(f.slice(projectRoot.length).replace(/\\/g, '/'))
    h.update(readFileSync(f))
  }
  return { fp: h.digest('hex').slice(0, 8), count: files.length, files }
}

/** 把 tag/fp/n 注入源码里的三行赋值；返回新源码（不改原文件）。 */
export function injectBuildStamp(source, { tag, fp, count, varNames = {} }) {
  const vTag = varNames.tag || 'BUILD_TAG'
  const vFp = varNames.fp || 'MODULE_FP'
  const vN = varNames.count || 'MODULE_N'
  return source
    .replace(new RegExp('^' + vTag + " = '[^']*'", 'm'), vTag + " = '" + tag + "'")
    .replace(new RegExp('^' + vFp + " = '[^']*'", 'm'), vFp + " = '" + fp + "'")
    .replace(new RegExp('^' + vN + " = '[^']*'", 'm'), vN + " = '" + count + "'")
}
