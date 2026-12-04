import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'

import { buildFile, readUint32BE } from '../injector/binary.js'
import { decodeUtf8, readGilPayloadFields } from './gil_extract_utils.js'
import { gilPathInSaveLevel, syncGilToTemp, tempDirOf } from './gil_paths.js'
import { externalLuaDestOf, parseScriptRegistry } from './gil_scripts.js'
import { buildEmptyNodeGraph, ensureMinimalContainers, nextGraphId } from './assets_node_graphs.js'
import { emitWireMessage, parseWireMessage, printableWireText, type WireField } from './static_assembly/wire.js'

export type MapsResultV1 = {
  schemaVersion: 1
  kind: 'gsts.maps'
  maps: readonly {
    mapId: number
    name?: string
    modifiedAt: string
    modifiedAtMs: number
    size: number
    recent: boolean
    sha256?: string
    locator: { kind: 'mapId'; mapId: number }
  }[]
}

export type ListMapsOptions = { includeHash?: boolean; includeName?: boolean }

export type ListMapsDependencies = {
  readdir?: typeof fs.readdirSync
  stat?: typeof fs.statSync
  readFile?: typeof fs.readFileSync
  now?: () => number
  warn?: (message: string) => void
}

export function listMaps(
  saveLevelDir: string,
  options: ListMapsOptions = {},
  dependencies: ListMapsDependencies = {}
): MapsResultV1 {
  const readdir = dependencies.readdir ?? fs.readdirSync
  const stat = dependencies.stat ?? fs.statSync
  const readFile = dependencies.readFile ?? fs.readFileSync
  const now = (dependencies.now ?? Date.now)()
  const warn = dependencies.warn ?? (() => {})
  const entryOf = (mapId: number, fullPath: string) => {
    const metadata = stat(fullPath)
    return {
      mapId,
      ...(options.includeName ? { name: readMapName(fullPath, warn) } : {}),
      modifiedAt: new Date(metadata.mtimeMs).toISOString(),
      modifiedAtMs: metadata.mtimeMs,
      size: metadata.size,
      recent: now - metadata.mtimeMs <= 30 * 60 * 1000,
      ...(options.includeHash
        ? { sha256: createHash('sha256').update(readFile(fullPath)).digest('hex') }
        : {}),
      locator: { kind: 'mapId' as const, mapId }
    }
  }
  const entries = readdir(saveLevelDir, { withFileTypes: true })
  // 新版存档子目录式布局（票 24 实测）：Save_Level/<mapId>/<mapId>.gil——数字目录内
  // 有同名 .gil 即视为地图。与平铺同名并存时只收子目录式（较新写入，与
  // gilPathInSaveLevel 的优先序一致），否则 maps:create 会算出撞 ID 的 nextId。
  const nestedIds = entries
    .filter((entry) => entry.isDirectory() && /^\d+$/.test(entry.name))
    .filter((entry) => {
      try {
        return stat(path.join(saveLevelDir, entry.name, `${entry.name}.gil`)).isFile()
      } catch {
        return false
      }
    })
    .map((entry) => entry.name)
  const nestedIdSet = new Set(nestedIds)
  const maps = entries
    .filter((entry) => {
      if (!entry.isFile() || !entry.name.toLowerCase().endsWith('.gil')) return false
      return !nestedIdSet.has(entry.name.replace(/\.gil$/i, ''))
    })
    .flatMap((entry) => {
      const rawId = entry.name.replace(/\.gil$/i, '')
      const mapId = Number(rawId)
      if (!/^\d+$/.test(rawId) || !Number.isSafeInteger(mapId) || mapId < 0) {
        warn(`skipping invalid map filename: ${entry.name}`)
        return []
      }
      return [entryOf(mapId, path.join(saveLevelDir, entry.name))]
    })
    .concat(nestedIds.map((id) => entryOf(Number(id), path.join(saveLevelDir, id, `${id}.gil`))))
    .sort((a, b) => b.modifiedAtMs - a.modifiedAtMs || a.mapId - b.mapId)
  return { schemaVersion: 1, kind: 'gsts.maps', maps }
}

// 关卡图名字 = GIL payload root 2（UTF-8，见 docs/game-engine-knowledge/gil-structure-semantics.md）
function readMapName(gilPath: string, warn: (message: string) => void): string | undefined {
  try {
    const { payload, fields } = readGilPayloadFields(gilPath)
    const name = fields.find((field) => field.p0 === 2 && field.depth === 1)
    return name ? decodeUtf8(payload.subarray(name.dataStart, name.dataEnd)) : undefined
  } catch {
    warn(`skipping unreadable map name: ${path.basename(gilPath)}`)
    return undefined
  }
}

// 地图注册表 Beyond_Local_Save_Player.gip（真实编辑器观察，map-name exp1 轮 6）：
//   顶层 {1: 页签树, 2[*]: 地图条目{1:ID, 2:名字UTF-8, 3:时间戳秒}, 3: 最近地图, 4: 未知}
//   页签树内“未分类页签”容器 {1:"未分类页签", 3:2, 5[*]: {1:1600, 2:图ID}}
//   编辑器列表读 .gip，不扫描目录；新 .gil 不注册则列表不可见
const GIP_FILENAME = 'Beyond_Local_Save_Player.gip'
const GIP_FOLDER_TYPE = 1600 // “未分类页签” typeValue

function gipPathOf(saveLevelDir: string): string {
  return path.join(saveLevelDir, '..', GIP_FILENAME)
}

// 双写目标：玩家级 gip + 编辑器活动目录 Temp 的 gip（编辑器列表只读 Temp gip，
// 玩家级 gip 仅兼容 CLI 自身；Temp 目录不存在时只剩玩家级）
function gipPathsOf(saveLevelDir: string): string[] {
  const paths = [gipPathOf(saveLevelDir)]
  const tempGip = path.join(tempDirOf(saveLevelDir), GIP_FILENAME)
  if (fs.existsSync(tempGip)) paths.push(tempGip)
  return paths
}

function readGipPayload(gipPath: string): Uint8Array {
  const bytes = new Uint8Array(fs.readFileSync(gipPath))
  return bytes.slice(20, -4)
}

function writeGip(gipPath: string, payload: Uint8Array) {
  const bytes = new Uint8Array(fs.readFileSync(gipPath))
  const header = {
    schema: readUint32BE(bytes, 4),
    headTag: readUint32BE(bytes, 8),
    fileType: readUint32BE(bytes, 12),
    tailTag: readUint32BE(bytes, bytes.length - 4)
  }
  fs.writeFileSync(gipPath, buildFile(payload, header))
}

function gipMapEntry(mapId: number, name: string, nowSec: number): WireField[] {
  return [
    { number: 1, wire: 0, value: mapId },
    { number: 2, wire: 2, value: new TextEncoder().encode(name) },
    { number: 3, wire: 0, value: nowSec }
  ]
}

// 在“未分类页签”容器内追加 {5: {1:1600, 2:图ID}}；同图链接已存在则跳过（round4 曾重复注册 1855）
function appendGipFolderLink(tabTree: WireField[], mapId: number): WireField[] {
  return tabTree.map((tab) => {
    if (tab.number !== 3 || tab.wire !== 2) return tab
    const tabMsg = parseWireMessage(tab.value as Uint8Array)
    if (!tabMsg || printableWireText(tabMsg.find((f) => f.number === 1 && f.wire === 2)?.value as Uint8Array) !== '未分类页签') {
      return tab
    }
    const hasLink = tabMsg.some(
      (f) =>
        f.number === 5 &&
        f.wire === 2 &&
        parseWireMessage(f.value as Uint8Array)?.some(
          (e) => e.number === 2 && e.wire === 0 && e.value === mapId
        )
    )
    if (hasLink) return tab
    const link = emitWireMessage([
      { number: 1, wire: 0, value: GIP_FOLDER_TYPE },
      { number: 2, wire: 0, value: mapId }
    ])
    return { ...tab, value: emitWireMessage([...tabMsg, { number: 5, wire: 2, value: link }]) }
  })
}

// 注册图到 .gip（顶层条目 + 页签链接）；.gip 不存在时跳过（warn）。
// 查重：mapId 已注册则更新条目（名字/时间戳）与链接，不追加（round4 曾重复注册 1855）
// 双写：玩家级 gip + 编辑器活动目录 Temp 的 gip（编辑器列表只读 Temp gip，2026-08-09 实测）
function gipRegister(
  saveLevelDir: string,
  mapId: number,
  name: string,
  warn: (message: string) => void
): void {
  for (const gipPath of gipPathsOf(saveLevelDir)) {
    if (!fs.existsSync(gipPath)) {
      warn(`skip .gip register (missing): ${gipPath}`)
      continue
    }
    const root = parseWireMessage(readGipPayload(gipPath))
    if (!root) throw new Error(`[error] malformed .gip payload: ${gipPath}`)
    const updated = root.map((field) => {
      if (field.number !== 1 || field.wire !== 2) return field
      const tabTree = parseWireMessage(field.value as Uint8Array)
      if (!tabTree) return field
      return { ...field, value: emitWireMessage(appendGipFolderLink(tabTree, mapId)) }
    })
    const nowSec = Math.floor(Date.now() / 1000)
    const entry = emitWireMessage(gipMapEntry(mapId, name, nowSec))
    let found = false
    const withEntry = updated.map((field) => {
      if (field.number !== 2 || field.wire !== 2) return field
      const old = parseWireMessage(field.value as Uint8Array)
      if (!old) return field
      const id = old.find((f) => f.number === 1 && f.wire === 0)?.value
      if (typeof id !== 'number' || id !== mapId) return field
      found = true
      return { ...field, value: entry }
    })
    const final = found ? withEntry : [...withEntry, { number: 2, wire: 2, value: entry }]
    writeGip(gipPath, emitWireMessage(final))
  }
}

// 更新 .gip 中地图条目名字（编辑器列表同步显示新名）；.gip 不存在时跳过
function gipRename(
  saveLevelDir: string,
  mapId: number,
  newName: string,
  warn: (message: string) => void
): void {
  for (const gipPath of gipPathsOf(saveLevelDir)) {
    if (!fs.existsSync(gipPath)) {
      warn(`skip .gip rename (missing): ${gipPath}`)
      continue
    }
    const root = parseWireMessage(readGipPayload(gipPath))
    if (!root) throw new Error(`[error] malformed .gip payload: ${gipPath}`)
    let found = false
    const updated = root.map((field) => {
      if (field.number !== 2 || field.wire !== 2) return field
      const entry = parseWireMessage(field.value as Uint8Array)
      if (!entry) return field
      const id = entry.find((f) => f.number === 1 && f.wire === 0)?.value
      if (typeof id !== 'number' || id !== mapId) return field
      found = true
      return {
        ...field,
        value: emitWireMessage(
          entry.map((f) =>
            f.number === 2 && f.wire === 2
              ? { ...f, value: new TextEncoder().encode(newName) }
              : f
          )
        )
      }
    })
    if (!found) {
      warn(`map ${mapId} not registered in .gip; editor list may keep old name`)
    }
    writeGip(gipPath, emitWireMessage(updated))
  }
}

export type RenameMapResult = {
  mapId: number
  gilPath: string
  oldName?: string
  newName: string
  backupPath?: string
  size: number
  sha256: string
}

export function renameMap(
  saveLevelDir: string,
  mapId: number,
  newName: string,
  dependencies: ListMapsDependencies = {}
): RenameMapResult {
  const warn = dependencies.warn ?? (() => {})
  // 子目录式/平铺两种布局都认（票 24）；不存在时回退平铺路径，让 ENOENT 报错与旧版一致
  const gilPath = gilPathInSaveLevel(saveLevelDir, mapId) ?? path.join(saveLevelDir, `${mapId}.gil`)
  const sourceBytes = new Uint8Array(fs.readFileSync(gilPath))
  const sourceSha = createHash('sha256').update(sourceBytes).digest('hex')
  const { payload, fields } = readGilPayloadFields(gilPath)
  const nameField = fields.find((field) => field.p0 === 2 && field.depth === 1)
  if (!nameField) {
    throw new Error(`[error] map ${mapId} has no name field (root 2)`)
  }
  const oldName = decodeUtf8(payload.subarray(nameField.dataStart, nameField.dataEnd))
  const root = parseWireMessage(payload)
  if (!root) throw new Error(`[error] malformed GIL payload: ${gilPath}`)
  const renamed = root.map((field) =>
    field.number === 2 && field.wire === 2
      ? { ...field, value: new TextEncoder().encode(newName) }
      : field
  )
  const newPayload = emitWireMessage(renamed)
  const header = {
    schema: readUint32BE(sourceBytes, 4),
    headTag: readUint32BE(sourceBytes, 8),
    fileType: readUint32BE(sourceBytes, 12),
    tailTag: readUint32BE(sourceBytes, sourceBytes.length - 4)
  }
  const newFile = buildFile(newPayload, header)
  const nowSha = createHash('sha256').update(new Uint8Array(fs.readFileSync(gilPath))).digest('hex')
  if (nowSha !== sourceSha) {
    throw new Error('[error] source GIL changed since read; aborting rename')
  }
  const backupDir = path.join(saveLevelDir, '.gsts', 'backups')
  fs.mkdirSync(backupDir, { recursive: true })
  const stamp = new Date().toISOString().replace(/[:.]/g, '-')
  const backupPath = path.join(backupDir, `${mapId}.gil.${stamp}.rename.bak`)
  fs.copyFileSync(gilPath, backupPath)
  fs.writeFileSync(gilPath, newFile)
  warn(`backup=${backupPath}`)
  gipRename(saveLevelDir, mapId, newName, warn)
  const tempCopied = syncGilToTemp(saveLevelDir, `${mapId}.gil`)
  if (tempCopied) warn(`temp-sync=${tempCopied}`)
  return {
    mapId,
    gilPath,
    oldName,
    newName,
    backupPath,
    size: newFile.length,
    sha256: createHash('sha256').update(newFile).digest('hex')
  }
}

export type CreateMapResult = {
  mapId: number
  gilPath: string
  name: string
  size: number
  sha256: string
  graphs: { graphId: number; name: string }[]
}

// 新建地图骨架（真实编辑器观察，map-name exp1 轮 4/5）：
//   root 1=地图ID、2=名字 UTF-8、34=1、39=账号ID（BeyondLocal 数字目录）、40=创建时间戳秒、41=1
//   header：schema 1 / headTag 0x0326 / fileType 2 / tailTag 0x0679
const FIRST_MAP_ID = 1073741825 // 图 ID 起点（gil-structure-semantics.md 自由新建节）

// 重新同步指定地图到编辑器活动目录 Temp + 双写 gip 注册（修复“编辑器看不到地图”）。
// 场景：maps:create/写回时游戏开着，编辑器内存版 gip 覆盖了磁盘注册；游戏关闭后
// 重跑本命令即可把 .gil 复制到 Temp 并重新注册条目/页签链接。
export function resyncMap(
  saveLevelDir: string,
  mapId: number,
  dependencies: ListMapsDependencies = {}
): { mapId: number; name: string; gilPath: string; size: number; tempPath: string | null } {
  const warn = dependencies.warn ?? (() => {})
  const gilPath = gilPathInSaveLevel(saveLevelDir, mapId)
  if (!gilPath) {
    throw new Error(`[error] map file not found: ${path.join(saveLevelDir, `${mapId}.gil`)}`)
  }
  const sourceBytes = new Uint8Array(fs.readFileSync(gilPath))
  const { payload, fields } = readGilPayloadFields(gilPath)
  const nameField = fields.find((field) => field.p0 === 2 && field.depth === 1)
  const name =
    (nameField && decodeUtf8(payload.subarray(nameField.dataStart, nameField.dataEnd))) ??
    `map-${mapId}`
  gipRegister(saveLevelDir, mapId, name, warn)
  const tempPath = syncGilToTemp(saveLevelDir, `${mapId}.gil`)
  return { mapId, name, gilPath, size: sourceBytes.length, tempPath }
}

export function createMap(
  saveLevelDir: string,
  name: string,
  dependencies: ListMapsDependencies & { graphs?: string[] } = {}
): CreateMapResult {  const warn = dependencies.warn ?? (() => {})
  const graphNames = dependencies.graphs ?? []
  for (const graphName of graphNames) {
    if (!graphName.trim()) throw new Error('[error] --graphs contains an empty name')
  }
  const existing = listMaps(saveLevelDir, {}, dependencies).maps
  const nextId = existing.length
    ? Math.max(...existing.map((map) => map.mapId)) + 1
    : FIRST_MAP_ID
  // 落盘形态与现役存档一致：Save_Level/<id>/<id>.gil（票 24 实测；平铺只在旧档出现）。
  // 编辑器/引擎都按数字子目录识别，平铺图会被编辑器迁移，迁移窗口里两份并存会读到旧图。
  const gilPath = path.join(saveLevelDir, String(nextId), `${nextId}.gil`)
  if (fs.existsSync(gilPath)) {
    throw new Error(`[error] target map file already exists: ${gilPath}`)
  }
  fs.mkdirSync(path.dirname(gilPath), { recursive: true })
  const playerIdDir = path.basename(path.dirname(saveLevelDir))
  const playerId = Number(playerIdDir)
  if (!/^\d+$/.test(playerIdDir) || !Number.isSafeInteger(playerId)) {
    throw new Error(
      `[error] cannot determine player account id from save level parent dir: ${playerIdDir}`
    )
  }
  // 预置空 root 4/8/27 段：新地图开箱即支持 assets:static-assemblies 元件闭包
  // （map_index 要求段存在，空段安全返回空记录；编辑器保存后自会补全/规范化）
  const payload = ensureMinimalContainers(
    emitWireMessage([
      { number: 1, wire: 0, value: nextId },
      { number: 2, wire: 2, value: new TextEncoder().encode(name) },
      { number: 4, wire: 2, value: new Uint8Array() },
      { number: 8, wire: 2, value: new Uint8Array() },
      { number: 27, wire: 2, value: new Uint8Array() },
      { number: 34, wire: 0, value: 1 },
      { number: 39, wire: 0, value: playerId },
      { number: 40, wire: 0, value: Math.floor(Date.now() / 1000) },
      { number: 41, wire: 0, value: 1 }
    ])
  )
  // 无 --graphs 也补最小 root 6/10 挂载容器（round4：缺容器游戏加载失败导致列表全空）；
  // 编辑器打开保存后自会补全其余 records
  const header = { schema: 1, headTag: 0x0326, fileType: 2, tailTag: 0x0679 }
  let file = buildFile(payload, header)

  const graphs: CreateMapResult['graphs'] = []
  if (graphNames.length > 0) {
    // 骨架已含 root 6/10（ensureMinimalContainers）：buildEmptyNodeGraph 逐个追加占位节点图
    // 节点图 ID 自动分配：空地图从固定起始值 1073741825 起递增（nextGraphId），名字 = 传入名字
    let nextPayload = payload
    for (const graphName of graphNames) {
      const graphId = nextGraphId(nextPayload)
      nextPayload = buildEmptyNodeGraph(nextPayload, graphId, graphName)
      graphs.push({ graphId, name: graphName })
    }
    file = buildFile(nextPayload, header)
  }

  fs.writeFileSync(gilPath, file)
  warn(`created=${gilPath}`)
  gipRegister(saveLevelDir, nextId, name, warn)
  const tempCopied = syncGilToTemp(saveLevelDir, `${nextId}.gil`)
  if (tempCopied) warn(`temp-sync=${tempCopied}`)
  return {
    mapId: nextId,
    gilPath,
    name,
    size: file.length,
    sha256: createHash('sha256').update(file).digest('hex'),
    graphs
  }
}

/**
 * 从首次保存模板补齐新地图骨架（root 3-49）。
 *
 * 背景（2026-08-21 实证）：maps:create 只生成 root 1/2/4/6/8/10/27/34/39/40/41 等基础段，
 * 引擎骨架（root 3/5/7/9/11-23/25/29-33/35-38/43-49，含地形 400 块、默认实体、UI、系统模板）
 * 需要用户首次在编辑器保存才补全。本函数从 `resources/first-save-template.gil`（用户首次
 * 保存后的干净图）复制这些骨架段，使新地图免去"必须人工首次保存"的前置门槛。
 *
 * 保留新地图的 root：1(mapId)/2(名称)/10(节点图)/34/39/40/41(创建标记)——这些是地图特有值；
 * 其余 root 全部用模板补齐。若目标已有同名 root 且非保留列表，也用模板覆盖（骨架应一致）。
 */
export function initFromTemplate(
  gilPath: string,
  templatePath: string,
  dependencies: ListMapsDependencies = {}
): { bytes: Uint8Array; replacedRoots: number[] } {
  const warn = dependencies.warn ?? (() => {})
  const source = fs.readFileSync(gilPath)
  const template = fs.readFileSync(templatePath)
  const sourceTop = parseWireMessage(source.slice(20, -4))
  const templateTop = parseWireMessage(template.slice(20, -4))
  if (!sourceTop || !templateTop) throw new Error('[error] malformed GIL payload')

  // 新地图保留的 root（地图特有值）
  const keepRoots = new Set([1, 2, 10, 34, 39, 40, 41])
  const replacedRoots: number[] = []

  // 收集模板的骨架 root（3-49，排除保留集合）
  const templateFields = templateTop.filter(
    (f) => f.number >= 3 && f.number <= 49 && !keepRoots.has(f.number)
  )
  // 从新地图中移除将被模板覆盖的 root
  const merged = sourceTop.filter((f) => !templateFields.some((t) => t.number === f.number))
  for (const tf of templateFields) {
    merged.push(tf)
    replacedRoots.push(tf.number)
  }
  // 按字段号排序保持稳定布局
  merged.sort((a, b) => a.number - b.number)

  const rebuilt = emitWireMessage(merged)
  const bytes = buildFile(rebuilt, {
    schema: readUint32BE(source, 4),
    headTag: readUint32BE(source, 8),
    fileType: readUint32BE(source, 12),
    tailTag: readUint32BE(source, source.length - 4)
  })
  warn(`init-from-template: replaced roots ${replacedRoots.join(',')}`)
  return { bytes, replacedRoots }
}

export interface CloneMapResult {
  mapId: number
  gilPath: string
  name: string
  size: number
  sha256: string
  sourceGilPath: string
  sourceSize: number
  sourceSha256: string
  /** 从内联 source 物化出来的外部 Lua 文件路径 */
  externalLuaFiles: string[]
  tempCopied?: string
}

/**
 * 克隆一张既有地图为新地图 ID：保留全部资产段（root 3-49，含 root 9 UI 树、
 * root 50 脚本登记表及其外部 Lua 文件引用），只改写地图特有根：
 *   root 1 = 新地图 ID / root 2 = 新名字 / root 39 = 玩家账号 / root 40 = 创建时间戳。
 *
 * 用途：把「编辑器导入 GIA 后的地图」作为基座，复制成新图再跑 `assets:ui container …`
 * 一条龙——比"每次都要用户重新导入 GIA"更适合做可复现交付；不改动源图（只读）。
 * 注册与 Temp 同步与 maps:create 一致（编辑器列表只读 Temp gip）。
 */
export function cloneMap(
  saveLevelDir: string,
  sourceGilPath: string,
  name: string,
  dependencies: ListMapsDependencies & { mapId?: number } = {}
): CloneMapResult {
  const warn = dependencies.warn ?? (() => {})
  if (!name.trim()) throw new Error('[error] --name 不能为空')
  if (!fs.existsSync(sourceGilPath)) {
    throw new Error(`[error] source map file not found: ${sourceGilPath}`)
  }
  const sourceBytes = new Uint8Array(fs.readFileSync(sourceGilPath))
  const sourceTop = parseWireMessage(sourceBytes.subarray(20, sourceBytes.length - 4))
  if (!sourceTop) throw new Error('[error] malformed GIL payload')
  const existing = listMaps(saveLevelDir, {}, dependencies).maps
  const mapId =
    dependencies.mapId ??
    (existing.length ? Math.max(...existing.map((map) => map.mapId)) + 1 : FIRST_MAP_ID)
  if (!Number.isSafeInteger(mapId) || mapId < 0) {
    throw new Error(`[error] invalid map id: ${mapId}`)
  }
  // 2026-12-04：新版存档是 <mapId>/<mapId>.gil 子目录式；clone 曾写扁平文件，
  // 导致 assets:* / map-id 解析 ENOENT（QAX API 测试台 1073741852 实测）。
  const mapDir = path.join(saveLevelDir, `${mapId}`)
  const gilPath = path.join(mapDir, `${mapId}.gil`)
  const existingTarget = gilPathInSaveLevel(saveLevelDir, mapId)
  if (existingTarget !== null) {
    throw new Error(`[error] target map file already exists: ${existingTarget}`)
  }
  fs.mkdirSync(mapDir, { recursive: true })
  const playerIdDir = path.basename(path.dirname(saveLevelDir))
  const playerId = Number(playerIdDir)
  if (!/^\d+$/.test(playerIdDir) || !Number.isSafeInteger(playerId)) {
    throw new Error(
      `[error] cannot determine player account id from save level parent dir: ${playerIdDir}`
    )
  }
  const nowSec = Math.floor(Date.now() / 1000)
  const nameBytes = new TextEncoder().encode(name)
  const rewritten = sourceTop.map((field) => {
    if (field.number === 1 && field.wire === 0) return { number: 1, wire: 0, value: mapId }
    if (field.number === 2 && field.wire === 2) return { number: 2, wire: 2, value: nameBytes }
    if (field.number === 39 && field.wire === 0) return { number: 39, wire: 0, value: playerId }
    if (field.number === 40 && field.wire === 0) return { number: 40, wire: 0, value: nowSec }
    return field
  })
  if (!rewritten.some((field) => field.number === 1)) {
    rewritten.unshift({ number: 1, wire: 0, value: mapId })
  }
  rewritten.sort((a, b) => a.number - b.number)
  const file = buildFile(emitWireMessage(rewritten), {
    schema: readUint32BE(sourceBytes, 4),
    headTag: readUint32BE(sourceBytes, 8),
    fileType: readUint32BE(sourceBytes, 12),
    tailTag: readUint32BE(sourceBytes, sourceBytes.length - 4)
  })
  fs.writeFileSync(gilPath, file)
  // 外部 Lua 副本：脚本登记表里的内联 source 物化到 <新图目录>/external_lua_file（真机读这份）
  const externalWritten: string[] = []
  for (const entry of parseScriptRegistry(file.subarray(20, file.length - 4))) {
    if (entry.source === null) continue
    const dest = externalLuaDestOf(gilPath, entry.filePath)
    fs.mkdirSync(path.dirname(dest), { recursive: true })
    fs.writeFileSync(dest, `\uFEFF${entry.source}`)
    externalWritten.push(dest)
  }
  warn(`cloned=${gilPath} from=${sourceGilPath} externalLua=${externalWritten.length}`)
  gipRegister(saveLevelDir, mapId, name, warn)
  const tempCopied = syncGilToTemp(saveLevelDir, `${mapId}.gil`)
  return {
    mapId,
    gilPath,
    name,
    size: file.length,
    sha256: createHash('sha256').update(file).digest('hex'),
    sourceGilPath,
    sourceSize: sourceBytes.length,
    sourceSha256: createHash('sha256').update(sourceBytes).digest('hex'),
    externalLuaFiles: externalWritten,
    ...(tempCopied ? { tempCopied } : {})
  }
}
