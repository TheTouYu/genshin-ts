#!/usr/bin/env node
// 把本地 master 自动同步到 origin（计划任务每 3 小时跑一次）。
// 设计：只做 fast-forward 推送，绝不 force；只推 master；失败只记日志、退出码非 0。
// 用 --git-dir/--work-tree 而不是 -C：Windows 上仓库根目录可能被外部进程锁住枚举。
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const REPO = path.dirname(path.dirname(fileURLToPath(import.meta.url)))
const LOG_DIR = path.join(process.env.USERPROFILE || process.env.HOME || '.', '.dsh', 'logs')
const LOG = path.join(LOG_DIR, 'cloud-sync.log')
const BRANCH = 'master'

const env = { ...process.env }
delete env.GIT_DIR
delete env.GIT_WORK_TREE
delete env.GIT_INDEX_FILE
env.GIT_SSH_COMMAND = env.GIT_SSH_COMMAND || 'ssh -o StrictHostKeyChecking=no -o BatchMode=yes'

const git = (args, opts = {}) =>
  execFileSync('git', ['--git-dir', path.join(REPO, '.git'), '--work-tree', REPO, ...args], {
    env,
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
    ...opts
  })

const log = (msg) => {
  const line = `[${new Date().toISOString()}] ${msg}`
  try {
    fs.mkdirSync(LOG_DIR, { recursive: true })
    fs.appendFileSync(LOG, line + '\n', 'utf8')
  } catch {}
  console.log(line)
}

function main() {
  try {
    const branch = git(['rev-parse', '--abbrev-ref', 'HEAD']).trim()
    if (branch !== BRANCH) return log(`skip: 当前分支 ${branch}（只同步 ${BRANCH}）`)

    let ahead = 0
    try {
      ahead = Number(git(['rev-list', '--count', `origin/${BRANCH}..${BRANCH}`]).trim() || 0)
    } catch {
      return log('skip: 没有 origin 或无法读取 origin/master')
    }
    if (ahead === 0) return log('no-op: 本地与 origin 一致')

    // 先 fetch，origin 被别人推过就交给人工（push 会失败并留日志）
    try {
      git(['fetch', '--quiet', 'origin', BRANCH], { timeout: 60000 })
    } catch (e) {
      return log(`fail: fetch 失败（网络/凭证）：${String(e.stderr || e.message).trim().split('\n')[0]}`)
    }
    ahead = Number(git(['rev-list', '--count', `origin/${BRANCH}..${BRANCH}`]).trim() || 0)
    if (ahead === 0) return log('no-op: fetch 后已一致')

    const out = git(['push', 'origin', `${BRANCH}:${BRANCH}`], { timeout: 180000 })
    const last = String(out).trim().split('\n').pop()
    log(`pushed ${ahead} commits → ${last || 'ok'}`)
    return 0
  } catch (e) {
    const msg = String(e.stderr || e.message || e).trim().split('\n').slice(-2).join(' | ')
    log(`fail: ${msg}`)
    process.exitCode = 1
  }
}

main()
