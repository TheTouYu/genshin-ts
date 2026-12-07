#!/usr/bin/env node
// assemble.mjs —— 把真实 lua/tetris 模块拼成**一个可注入的场景脚本**
//
// 为什么要有它（2026-12-07）：
//   多人出图原先靠手搓代码（mp_final.lua 4071 行）——它是把 config/view_skill/platform/render
//   整份复制进一个文件，再在末尾手画一屏。复制一次还行，task-1/2/3 三张卡各要一套就必然漂：
//   改 config 的颜色、改 view_skill 的节点，图还是旧的。
//   本文件按 mp_final.lua 头部的同一手法（每个模块包成 IIFE → local NAME = (...)()）自动拼装，
//   拼的是**仓库里的真模块**，所以图 = 真代码跑出来的样子。
//
// 判据（拼错就当场报错，不静默出图）：
//   A1 依赖文件存在、非空
//   A2 依赖以 return <IDENT> 结尾（否则 IIFE 拿到 nil，症状是整屏空白）
//   A3 依赖里不许出现 require(（模拟器脚本宿主没有模块系统）
//   A4 场景里不许重新声明依赖名（会遮蔽成 nil —— mp_final README 坑 #6 就是这么踩的）

import { readFileSync, existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
export const ROOT = join(here, '..', '..', '..')

// 名字 → 仓库相对路径。新增模块只在这里加一行。
export const MODULES = {
  CFG: 'lua/tetris/config.lua',
  LAY: 'lua/tetris/view_layers.lua',
  NODE: 'lua/tetris/view_node.lua',
  KIT: 'lua/tetris/view_kit.lua',
  BVIEW: 'lua/tetris/view_board.lua',
  SKV: 'lua/tetris/view_skill.lua',
  FX: 'lua/tetris/view_fx.lua',
  PAIR: 'lua/tetris/view_pair.lua',
  SETTLE: 'lua/tetris/view_settle.lua',
  SEAT: 'lua/tetris/core_seatwire.lua',
  LOBBY: 'lua/tetris/view_lobby.lua',          // 大厅四屏（2026-12-07 task-A）
  FXRUN: 'lua/tetris/core_fx_run.lua',         // 描述贴片时间窗调度器（2026-12-07 task-B）
  PLT: 'lua/tetris/platform.lua',
  RND: 'lua/tetris/render.lua',
  COMMON: '.scratch/mp-proto/render/mp_common.lua',
}

export function readScene(name) {
  const p = join(here, name)
  if (!existsSync(p)) throw new Error('场景文件不存在: ' + name)
  return readFileSync(p, 'utf8')
}

function inlineDep(name) {
  const rel = MODULES[name]
  if (!rel) throw new Error('未知模块名: ' + name)
  const p = join(ROOT, rel)
  if (!existsSync(p)) throw new Error('依赖不存在: ' + rel)
  const src = readFileSync(p, 'utf8')
  if (!src.trim()) throw new Error('依赖为空: ' + rel)
  if (!/return\s+[A-Za-z_][A-Za-z0-9_]*\s*;?\s*$/.test(src)) {
    throw new Error(rel + ' 没有以 return <IDENT> 结尾 —— IIFE 会拿到 nil')
  }
  if (/\brequire\s*\(/.test(src)) throw new Error(rel + ' 里有 require()，脚本宿主没有模块系统')
  return '-- ==================== inline ' + rel + ' ====================\n'
    + 'local ' + name + ' = (function()\n' + src + '\nend)()\n'
}

export function assemble({ deps = [], scene }) {
  const head = '-- 本文件由 .scratch/mp-proto/render/assemble.mjs 生成：请改 lua/ 里的模块或场景源，不要手改生成物\n'
  const parts = [head]
  for (const name of deps) parts.push(inlineDep(name))
  // A4：场景里不许重复声明依赖名
  for (const name of deps) {
    const re = new RegExp('^\\s*local\\s+[A-Za-z_][A-Za-z0-9_]*\\s*,\\s*' + name + '\\b|^\\s*local\\s+' + name + '\\s*=', 'm')
    if (re.test(scene)) throw new Error('场景重复声明了依赖名 ' + name + '（会遮蔽成 nil）')
  }
  parts.push('-- ==================== scene body ====================\n')
  parts.push(scene)
  return parts.join('\n')
}
