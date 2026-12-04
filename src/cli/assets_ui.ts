import { createHash } from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

import { mapIdFromGil } from '../../ui/src/anchor.js'
import {
  CLIENT_CONTROL_KINDS,
  createClientContainerCandidate,
  createClientControlCandidate,
  type ClientControlKind,
  createLayoutCandidate,
  createUiCandidate,
  type CreateControlKind,
  defaultCreateSurface,
  resolveSurfaceTarget
} from '../../ui/src/create.js'
import { createTemplateCandidate, templateizeTargetInfo } from '../../ui/src/templateize.js'
import { createClientControlTemplate } from '../../ui/src/client-template.js'
import { createFloatingPageCandidate } from '../../ui/src/floating-page.js'
import { createTabCandidate } from '../../ui/src/tab.js'
import { collectUsedControlIds } from '../../ui/src/create.js'
import { parseRoot9 } from '../../ui/src/record.js'
import {
  parseUiSemanticCommand,
  runUiSemanticCommand,
  type UiSemanticCliContext
} from '../../ui/src/cli.js'
import {
  buildUiAdvancedCandidate,
  isUiAdvancedArgv0,
  parseUiAdvancedCommand
} from './assets_ui_advanced.js'
import {
  containerUsage,
  isContainerSubcommand,
  runContainerCommand
} from './assets_ui_container.js'
import type { GstsConfig, GstsInjectConfig } from '../compiler/gsts_config.js'
import { resolveGilTarget, saveLevelDirOf, syncGilToTemp } from './gil_paths.js'
import {
  cloneTemplate,
  cloneUiControl,
  createFloatingPage,
  createFloatingPageRich,
  createUiControl,
  createUiImageControl,
  createUiTemplate,
  deleteFloatingPageFamily,
  deleteUiControl,
  listButtonStates,
  listPageVariables,
  listTemplates,
  listUiControls,
  listUiRecords,
  setAssetColor,
  updateUiAssetReference,
  updateUiControl,
  type UiCreateType,
  type UiUpdateOptions
} from './gil_ui.js'
import { resyncMap } from './maps.js'
import { clientUiRootStatus, ensureClientUiHierarchyRoots } from '../../ui/src/container-subtree.js'
import { prettyStableJson } from './static_assembly/json.js'
import { cssColorToArgb } from './static_assembly/library_css.js'

type Command =
  | 'list'
  | 'clone'
  | 'update'
  | 'template'
  | 'create'
  | 'delete'
  | 'variables'
  | 'states'
type TemplateSub = 'list' | 'clone' | 'create' | 'from-control'
type Format = 'text' | 'json'
type Vector2 = readonly [number, number]

/** create --type 可接受 token（legacy + 票05 L2 语义 kind + 布局创建） */
type CreateCliType =
  | UiCreateType
  | 'image'
  | 'input-box'
  | 'message-queue'
  | 'tab'
  | 'layout'
  | 'client-container'
  | 'client-textbox'
  | 'client-cursor-area'
  | 'client-reference'
  | 'client-grid'
  | 'client-button'
  | 'client-textwindow'
  | 'client-keyhint'
  | 'client-image'
  | 'client-animation'
  | 'client-fullscreen-animation'
/** L2 语义 create 路由 kind（donor 支持矩阵见 ui/src/create.ts）；其余走 legacy 旧契约 */
const SEMANTIC_CREATE_KINDS = new Set<CreateCliType>([
  'custom-button',
  'textbox',
  'image',
  'input-box',
  'message-queue',
  'layout',
  'client-container'
])

function usage(exitCode = 1): never {
  const output = [
    'List, clone (create) or update screen UI controls and templates (root 9).',
    '',
    'Usage: gsts assets:ui [list|anchor|diff|clone|create|update|template] [options]',
    '',
    '  list: gsts assets:ui list [--tree|--flat] [--kind <kind>] [--path <path>] [--gil <file>] [--format text|json]',
    '  anchor save: gsts assets:ui anchor save --label <名> [--gil <file>] [--format text|json]',
    '  anchor list: gsts assets:ui anchor list [--format text|json]',
    '  diff: gsts assets:ui diff --anchor <label|file> [--gil <file>] [--format text|json]',
    '  legacy list: gsts assets:ui list --gil <file> --format json (records 级列表，语义视图见 --tree/--flat)',
    '  clone: gsts assets:ui clone <source-id> --id <new-id> [options]',
    '  create: gsts assets:ui create --type textbox|interactive-button|custom-button|image|floating-page --id <new-id> [options]',
    '  create (L2, 票05): gsts assets:ui create --type custom-button|textbox|image|input-box|message-queue',
    '                     --on layout:<ID|名称>|container:<容器ID>|悬浮页:<页ID|名>:<容器ID>',
    '                     [--id <new-id>] [--name <n>] [--position <x,y>] [--size <w,h>] [--output <file>]',
    '  create layout:    gsts assets:ui create --type layout [--name <布局名>] [--id <起始ID>] [--output <file>]',
    '  create container: gsts assets:ui create --type client-container --on layout:<ID|名称> [--id <容器ID>] [--name <名>]',
    '                     # 两件套：容器组(f502=23)+容器节点(f502=86)；布局 f503 尾部追加；donor=2026-10-23 hl 差分',
    '                     # 新建布局=克隆默认布局官方预置全集（轮1/2）；名字重名自动 _1/_2',
    '                     # donor 支持矩阵=真实编辑器样本：按钮 轮4/26；输入框 轮19/64；文本框/图片 轮64；队列 轮51(仅布局)',
    '                     # --id 缺省=避让扫描分配（禁 max+1）；--text/--color/--font-size 本轮 fail-closed',
    '  容器子树一条龙（导入后的 root9 容器模板 → 布局实例 → 脚本挂载；默认 dry-run，写回须 --write --yes）：',
    '  container discover: gsts assets:ui container discover --gil <file> [--baseline <before.gil>]',
    '                     [--container <ID|名字|all>] [--format text|json]',
    '                     # 自动发现 client-container 模板（族 4），递归列出 组→节点→全部子控件',
    '  container instantiate: gsts assets:ui container instantiate --gil <file> [--baseline <before.gil>]',
    '                     [--container <ID|名字|all>] [--layout <ID|名字>] [--id <实例组ID>] [--force]',
    '                     [--output <file> | --write --yes] [--format text|json]',
    '                     # 复制整棵子树 → 布局实例（f504=布局、f502.f13=模板组、布局 f503 追加、',
    '                     # 模板 f14 实例列表追加、f74 脚本挂载随记录复制到布局节点；含回读同构自检）',
    '  container save-template: gsts assets:ui container save-template --instance <ID|名字> [--gil <file>]',
    '                     [--name <新模板名>] [--id <模板组ID>] [--output <file> | --write --yes]',
    '                     # 实例复制成模板（实例改指新模板 + 同名去重 _1/_2；旧模板实例列表摘除；源实例保留）',
    '  update: gsts assets:ui update <control-id> [--name|--text|--content|--position|--size|--color|--font-size|--align|--asset <素材ID>]',
    '  delete: gsts assets:ui delete <control-id> [--output <file>|--write]',
    '  template list: gsts assets:ui template list [--gil <file>] [--format json]',
    '  template clone: gsts assets:ui template clone <source-id> --id <new-id> [--name <name>] [--top-level]',
    '                  # --top-level：删掉 f504 建成模板根（顶层模板记录没有 f504，见 cell/容器组实测）',
    '  template create: gsts assets:ui template create --id <模板ID> --asset <素材索引ID> [--name <n>] [--position <x,y>] [--size <w,h>]',
    '  template from-control: gsts assets:ui template from-control <source-id> [--id <模板ID>] [--name <n>]',
    '                     [--output <file> | --write --yes]',
    '                     # 客户端控件实例→模板：去 f504 + f502{12{seq}}+f502{14{}}；模板 GUID=InstantiateClientUIControl 模板索引',
    '  variables list: gsts assets:ui variables list [--gil <file>] [--page <悬浮交互页ID>] [--format json]',
    '  states: gsts assets:ui states --id <自定义按钮ID> [--gil <file>] [--format json]',
    '  variables list: gsts assets:ui variables list [--page <悬浮交互页ID>] [--gil <file>] [--format json]',
    '',
    '  高级控件命令面（票10 · donor 驱动字节级闭合；默认 dry-run，写回须 --write --yes）：',
    '  create --type floating-page --on library [--name <n>] [--id <实体ID>]',
    '        # 纯添加 3 条单条族（轮24 形态；旧 BUILTIN 合并形态不再产出）',
    '  create --type tab --on container:<容器ID>|悬浮页:<页ID>:<容器ID> [--name] [--id]',
    '  floating-page variable add --page <实体ID> --name <n> --type int|float|str|text',
    '  container add --page <实体ID> [--id <容器ID>] [--active on|off]',
    '  container active --container <容器ID> on|off',
    '  tab page add --tab <页签ID> [--name <n>] [--text <s>]',
    '  tab page rename --tab <页签ID> --page <n> [--name <n>] [--text <s>]',
    '  tab page default --tab <页签ID> --page <n>',
    '  tab page server-event --tab <页签ID> --page <n> on|off',
    '  tab page container-state --tab <页签ID> --page <n> [--container <ID>:show|hide]... [--remove <ID>] [--enable|--disable]',
    '  tab page control-state  --tab <页签ID> --page <n> [--control <ID>:show|hide]... [--remove <ID>] [--enable|--disable]',
    '  state material add --target <按钮ID> --state normal|hover|press --member text|image [--text] [--color #RRGGBB]',
    '  state material remove --target <组ID> --member <成员ID>',
    '  material update --target <成员ID> [--text <s>] [--color #RRGGBB]',
    '  rich-image set --target <输入框ID> --resource <官方图形ID> [--text <含{5:img_1}的富文本>]',
    '  queue style add --target <队列ID> --material text|image [--text] [--color] [--font-size N]',
    '  queue message add --target <队列ID> [--name <n>]',
    '  queue message style --target <队列ID> --message <n> --style <n>',
    '  queue timed-show --target <队列ID> on|off [--seconds F]',
    '  queue insert --target <队列ID> head|tail',
    '',
    'Options:',
    '  --gil <file>            explicit GIL source',
    '  --donor-gil <file>      donor GIL containing the source control (clone only)',
    '  --output <file>         create output without overwriting',
    '  --write                 atomically write source GIL after backup',
    '  --name <name>           set control name',
    '  --content <text>        set display content (textbox path)',
    '  --text <text>           = --content 别称（update 通用；create 侧 fail-closed 本轮）',
    '  --asset <id>            image control: 素材索引 ID (= 素材库容器 ID)',
    '  --layout <id>           image control: 目标布局 ID (default 1073741825 默认布局)',
    '  --position <x,y>        set center position (editor coords; y 向上: 0=bottom, 900=top)',
    '  --size <w,h>            set size (width,height)',
    '  --format <text|json>    output format (default: text)',
    '  -h, --help              show help',
    '',
    'These commands modify .gil asset structures. They are not GIA NodeGraph injection,',
    'runtime createPrefab, or editor/game verification.'
  ].join('\n')
  console[exitCode === 0 ? 'log' : 'error'](output)
  process.exit(exitCode)
}

function value(argv: readonly string[], index: number): string {
  const result = argv[index + 1]
  if (!result || result.startsWith('--')) usage()
  return result
}

function argvValue(argv: readonly string[], option: string): string | undefined {
  const index = argv.indexOf(option)
  if (index < 0) return undefined
  const result = argv[index + 1]
  return result && !result.startsWith('--') ? result : undefined
}

/** 票10 create floating-page 显式三元组 ID（--id 实体，容器/关闭按钮顺延；须全空闲） */
function idTripleCli(
  parsed: ReturnType<typeof parseRoot9>,
  rawId: number
): { entity: number; container: number; closeButton: number } {
  const entity = rawId
  const triple = { entity, container: entity + 1, closeButton: entity + 2 }
  const used = collectUsedControlIds(parsed)
  for (const [key, id] of Object.entries(triple)) {
    if (used.has(id)) throw new Error(`[error] --id 三元组 ${key}=${id} 已被占用，请避让`)
  }
  return triple
}

function nonNegativeId(raw: string, option: string): number {
  const result = Number(raw)
  if (!Number.isSafeInteger(result) || result < 0)
    throw new Error(`[error] ${option} must be a non-negative safe integer`)
  return result
}

function parseVector2(raw: string, option: string): Vector2 {
  const parts = raw.split(',')
  if (parts.length !== 2) throw new Error(`[error] ${option} must be x,y or w,h`)
  const values = parts.map((part) => Number(part))
  if (values.some((value) => !Number.isFinite(value)))
    throw new Error(`[error] ${option} must contain numbers`)
  return [values[0], values[1]]
}

function parseArgs(argv: readonly string[]) {
  let command: Command = 'list'
  let templateSub: TemplateSub = 'list'
  let gilPath: string | undefined
  let donorGilPath: string | undefined
  let systemDonorPath: string | undefined
  let topLevel = false      // template clone --top-level：建成顶层模板（删掉 f504）
  let outputPath: string | undefined
  let write = false
  let format: Format = 'text'
  let targetId: number | undefined
  let newId: number | undefined
  let pageId: number | undefined
  let name: string | undefined
  let content: string | undefined
  let position: Vector2 | undefined
  let size: Vector2 | undefined
  let createType: CreateCliType | undefined
  let rich = false
  let variables: Array<{ name: string; type: number }> | undefined
  let assetId: number | undefined
  let layoutId: number | undefined
  let color: string | undefined
  let onRaw: string | undefined
  let text: string | undefined
  let fontSize: number | undefined
  let align: 'left' | 'center' | 'right' | undefined
  let yes = false
  let orphanOk = false
  let index = 0
  if (
    argv[0] === 'list' ||
    argv[0] === 'clone' ||
    argv[0] === 'create' ||
    argv[0] === 'update' ||
    argv[0] === 'template' ||
    argv[0] === 'delete' ||
    argv[0] === 'variables' ||
    argv[0] === 'states'
  ) {
    command = argv[0]
    index++
    if (command === 'template') {
      if (
        argv[1] === 'list' ||
        argv[1] === 'clone' ||
        argv[1] === 'create' ||
        argv[1] === 'from-control'
      ) {
        templateSub = argv[1]
        index++
      } else {
        usage()
      }
    } else if (command === 'variables') {
      if (argv[1] === 'list') {
        index++
      } else {
        usage()
      }
    }
  }
  for (; index < argv.length; index++) {
    const arg = argv[index]
    if (arg === '--gil') gilPath = value(argv, index++)
    else if (arg === '--donor-gil') donorGilPath = value(argv, index++)
    else if (arg === '--system-donor') systemDonorPath = value(argv, index++)
    else if (arg === '--output') outputPath = value(argv, index++)
    else if (arg === '--top-level') topLevel = true
    else if (arg === '--write') write = true
    else if (arg === '--format') {
      const raw = value(argv, index++)
      if (raw !== 'text' && raw !== 'json') throw new Error('[error] --format must be text or json')
      format = raw
    } else if (arg === '--id') {
      const v = nonNegativeId(value(argv, index++), '--id')
      newId = v
      if (command === 'states') targetId = v
    } else if (arg === '--page') pageId = nonNegativeId(value(argv, index++), '--page')
    else if (arg === '--rich') rich = true
    else if (arg === '--variable') {
      const raw = value(argv, index++)
      const [vname, vtype] = raw.split(':')
      const typeMap: Record<string, number> = { int: 0, float: 1, str: 2, text: 3 }
      const vtypeNum = typeMap[vtype ?? '']
      if (!vname || vtypeNum === undefined)
        throw new Error(`[error] --variable 格式: 名:int|float|str|text`)
      ;(variables ??= []).push({ name: vname, type: vtypeNum })
    } else if (arg === '--name') name = value(argv, index++)
    else if (arg === '--content') content = value(argv, index++)
    else if (arg === '--position') position = parseVector2(value(argv, index++), '--position')
    else if (arg === '--size') size = parseVector2(value(argv, index++), '--size')
    else if (arg === '--type') {
      const raw = value(argv, index++)
      if (
        raw !== 'textbox' &&
        raw !== 'interactive-button' &&
        raw !== 'custom-button' &&
        raw !== 'image' &&
        raw !== 'floating-page' &&
        raw !== 'input-box' &&
        raw !== 'message-queue' &&
        raw !== 'tab' &&
        raw !== 'layout' &&
        raw !== 'client-container' &&
        !raw.startsWith('client-')
      ) {
        throw new Error(
          '[error] --type must be textbox, interactive-button, custom-button, image, ' +
            'floating-page, input-box, message-queue, tab, layout, client-container or client-<控件类型>'
        )
      }
      createType = raw as CreateCliType
    } else if (arg === '--asset') assetId = nonNegativeId(value(argv, index++), '--asset')
    else if (arg === '--color') color = value(argv, index++)
    else if (arg === '--layout') layoutId = nonNegativeId(value(argv, index++), '--layout')
    else if (arg === '--on') onRaw = value(argv, index++)
    else if (arg === '--text') text = value(argv, index++)
    else if (arg === '--font-size') {
      const raw = value(argv, index++)
      const parsed = Number(raw)
      if (!Number.isFinite(parsed) || parsed <= 0 || !Number.isInteger(parsed))
        throw new Error('[error] --font-size 须为正整数')
      fontSize = parsed
    } else if (arg === '--yes') yes = true
    else if (arg === '--orphan-ok') orphanOk = true
    else if (arg === '--align') {
      const raw = value(argv, index++)
      if (raw !== 'left' && raw !== 'center' && raw !== 'right')
        throw new Error('[error] --align must be left, center or right')
      align = raw
    } else if (arg === '--help' || arg === '-h') usage(0)
    else if (
      command !== 'list' &&
      command !== 'variables' &&
      command !== 'states' &&
      targetId === undefined
    ) {
      targetId = nonNegativeId(arg, 'control-id')
    } else usage()
  }
  if (command === 'clone' && targetId === undefined)
    throw new Error('[error] clone requires <source-id>')
  if (command === 'clone' && newId === undefined)
    throw new Error('[error] clone requires --id <new-id>')
  if (command === 'create' && createType === undefined)
    throw new Error(
      '[error] create requires --type <textbox|interactive-button|custom-button|image|' +
        'floating-page|input-box|message-queue>'
    )
  // 旧契约：image（legacy，无 --on）需要 --asset；语义路径（--on）用编辑器默认图片形态
  if (command === 'create' && createType === 'image' && assetId === undefined && onRaw === undefined)
    throw new Error('[error] create --type image requires --asset <素材索引ID>（或使用 --on 走语义路径）')
  // 票05 L2：语义 kind 允许不指定 --id（候选分配器避让扫描）；
  // custom-button/input-box/message-queue 默认布局直达；textbox/image 需显式 --on 才走语义路径
  const semanticAutoId =
    createType === 'custom-button' ||
    createType === 'input-box' ||
    createType === 'message-queue' ||
    createType === 'tab' ||
    createType === 'floating-page' ||
    createType === 'layout' ||
    createType === 'client-container' ||
    createType !== undefined && createType.startsWith('client-')
  const semanticViaOn =
    onRaw !== undefined && (createType === 'textbox' || createType === 'image')
  if (command === 'create' && newId === undefined && !(semanticAutoId || semanticViaOn)) {
    throw new Error('[error] create requires --id <new-id>')
  }
  if (command === 'states' && targetId === undefined)
    throw new Error('[error] states requires --id <自定义按钮ID>')
  if (command === 'update' && targetId === undefined)
    throw new Error('[error] update requires <control-id>')
  if (command === 'delete' && targetId === undefined)
    throw new Error('[error] delete requires <control-id>')
  if (command === 'template' && templateSub === 'from-control' && targetId === undefined) {
    throw new Error('[error] template from-control requires <source-id>（客户端控件实例 ID）')
  }
  const semanticTemplateCreate =
    command === 'template' &&
    templateSub === 'create' &&
    newId === undefined &&
    targetId !== undefined &&
    assetId === undefined
  if (command === 'template' && templateSub === 'create' && !semanticTemplateCreate) {
    if (newId === undefined)
      throw new Error('[error] template create requires --id <模板ID>（legacy）或 <官方控件ID>（语义路径，票05波2）')
    if (assetId === undefined)
      throw new Error('[error] template create requires --asset <素材索引ID>（legacy；语义路径用 <官方控件ID>）')
  }
  // --text = --content 别称（2026-10-14 修复：update 侧此前被静默丢弃）
  if (text !== undefined && content !== undefined && text !== content) {
    throw new Error('[error] --text 与 --content 同时给出且不一致（同一参数，二选一）')
  }
  if (text !== undefined) content = content ?? text
  if (
    command === 'update' &&
    name === undefined &&
    content === undefined &&
    position === undefined &&
    size === undefined &&
    assetId === undefined &&
    color === undefined &&
    fontSize === undefined &&
    align === undefined
  ) {
    throw new Error(
      '[error] update requires at least one of --name/--text/--content/--position/--size/--asset/--color'
    )
  }
  if (write && outputPath) throw new Error('[error] --write and --output are mutually exclusive')
  return {
    command,
    templateSub,
    gilPath,
    donorGilPath,
    systemDonorPath,
    topLevel,
    outputPath,
    write,
    format,
    targetId,
    newId,
    pageId,
    name,
    content,
    position,
    size,
    createType,
    rich,
    variables,
    assetId,
    layoutId,
    color,
    on: onRaw,
    text,
    fontSize,
    align,
    yes,
    orphanOk
  }
}

function resolveGilPath(args: { gilPath?: string }, projectConfig: GstsConfig | undefined): string {
  if (args.gilPath) return path.resolve(args.gilPath)
  const inject: GstsInjectConfig = { ...(projectConfig?.inject ?? {}) }
  if (inject.mapId === undefined) {
    throw new Error(
      '[error] mapId is required; use --gil, or provide a project config with inject.mapId'
    )
  }
  return resolveGilTarget(inject).gilPath
}

function writeNew(outputPath: string, contents: Uint8Array): string {
  const absolute = path.resolve(outputPath)
  if (fs.existsSync(absolute)) throw new Error(`[error] output already exists: ${absolute}`)
  fs.mkdirSync(path.dirname(absolute), { recursive: true })
  fs.writeFileSync(absolute, contents)
  return absolute
}

function backupPath(gilPath: string): string {
  const directory = path.join(saveLevelDirOf(gilPath), '.gsts', 'backups')
  fs.mkdirSync(directory, { recursive: true })
  const stamp = new Date().toISOString().replace(/[:.]/g, '-')
  return path.join(directory, `${path.basename(gilPath)}.${stamp}.bak`)
}

function sha256(bytes: Uint8Array): string {
  return createHash('sha256').update(Buffer.from(bytes)).digest('hex')
}

function writeBack(
  gilPath: string,
  candidate: Uint8Array,
  sourceHash: string,
  mapId?: number
): string {
  const currentHash = sha256(new Uint8Array(fs.readFileSync(gilPath)))
  if (currentHash !== sourceHash) {
    throw new Error(
      `[error] source changed during operation: expected ${sourceHash}, got ${currentHash}`
    )
  }
  const backup = backupPath(gilPath)
  fs.copyFileSync(gilPath, backup)
  fs.writeFileSync(gilPath, candidate)
  try {
    if (mapId !== undefined) {
      resyncMap(saveLevelDirOf(gilPath), mapId)
    } else {
      // --gil 直接指定路径时无 mapId，仍同步 Temp 文件（编辑器活动目录）
      syncGilToTemp(saveLevelDirOf(gilPath), path.basename(gilPath))
    }
  } catch {
    // best-effort temp sync
  }
  return backup
}

async function execute(argv: readonly string[], projectConfig: GstsConfig | undefined) {
  // 票 04 语义命令面（list/anchor/diff）：先于旧命令解析，只读
  if (argv[0] === 'list' || argv[0] === 'anchor' || argv[0] === 'diff') {
    const command = parseUiSemanticCommand(argv)
    // anchor list 不需要 GIL 文件（只读本地锚点目录）
    if (command.name === 'anchor-list') {
      await runUiSemanticCommand(command, {
        gilPath: '',
        sourceBytes: new Uint8Array(),
        sourceSha256: ''
      })
      return
    }
    const gilArg = argvValue(argv, '--gil')
    const gilPath = gilArg
      ? path.resolve(gilArg)
      : resolveGilPath({ gilPath: undefined }, projectConfig)
    if (!fs.existsSync(gilPath) || !fs.statSync(gilPath).isFile()) {
      throw new Error(`[error] gil not found: ${gilPath}`)
    }
    const sourceBytes = new Uint8Array(fs.readFileSync(gilPath))
    const sourceSha256 = sha256(sourceBytes)
    const context: UiSemanticCliContext = {
      gilPath,
      mapId:
        projectConfig?.inject?.mapId !== undefined
          ? String(projectConfig.inject.mapId)
          : mapIdFromGil(gilPath),
      sourceBytes,
      sourceSha256
    }
    await runUiSemanticCommand(command, context)
    return
  }
  // 容器子树一条龙（discover / instantiate / save-template）：先于旧高级命令面
  // （'container' 也在高级命令根里，但 add/active 仍走旧路径）
  if (argv[0] === 'container' && !isContainerSubcommand(argv[1])) {
    // `assets:ui container` / `container --help`：只打印子命令说明，不要求 GIL
    if (argv[1] === undefined || argv[1] === '--help' || argv[1] === '-h') {
      console.log(containerUsage())
      process.exit(0)
    }
  }
  if (argv[0] === 'container' && isContainerSubcommand(argv[1])) {
    const gilCArg = argvValue(argv, '--gil')
    const gilCPath = gilCArg
      ? path.resolve(gilCArg)
      : resolveGilPath({ gilPath: undefined }, projectConfig)
    if (!fs.existsSync(gilCPath) || !fs.statSync(gilCPath).isFile()) {
      throw new Error(`[error] gil not found: ${gilCPath}`)
    }
    const sourceCBytes = new Uint8Array(fs.readFileSync(gilCPath))
    const sourceCHash = sha256(sourceCBytes)
    runContainerCommand(argv.slice(1), {
      gilPath: gilCPath,
      sourceBytes: sourceCBytes,
      sourceHash: sourceCHash,
      writeBack: (candidate) =>
        writeBack(gilCPath, candidate, sourceCHash, projectConfig?.inject?.mapId),
      ...(projectConfig?.inject?.mapId !== undefined
        ? { mapId: projectConfig.inject.mapId }
        : {})
    })
    return
  }
  // 票10 高级控件命令面（floating-page/container/tab/state/material/rich-image/queue）
  // 自带 gil 解析（先于 legacy parseArgs——其命令表不含高级根命令）
  if (isUiAdvancedArgv0(argv[0])) {
    const gilAdvArg = argvValue(argv, '--gil')
    const gilAdvPath = gilAdvArg
      ? path.resolve(gilAdvArg)
      : resolveGilPath({ gilPath: undefined }, projectConfig)
    if (!fs.existsSync(gilAdvPath) || !fs.statSync(gilAdvPath).isFile()) {
      throw new Error(`[error] gil not found: ${gilAdvPath}`)
    }
    const sourceAdvBytes = new Uint8Array(fs.readFileSync(gilAdvPath))
    const sourceAdvHash = sha256(sourceAdvBytes)
    const command = parseUiAdvancedCommand(argv)
    const candidate = buildUiAdvancedCandidate(sourceAdvBytes, command)
    const jsonAdv = argv.includes('--format') && argv[argv.indexOf('--format') + 1] === 'json'
    const log2 = (line: string) => (jsonAdv ? console.error(line) : console.log(line))
    const summary: Record<string, unknown> = {
      schemaVersion: 1,
      kind: candidate.summary.kind ?? 'ui-advanced-candidate',
      op: candidate.op,
      sourceSha256: sourceAdvHash,
      ...candidate.summary
    }
    summary.candidateSha256 = sha256(candidate.bytes)
    log2(`op=${candidate.op}`)
    for (const [k, v] of Object.entries(candidate.summary)) log2(`${k}=${String(v)}`)
    log2(`candidateSha256=${summary.candidateSha256}`)
    const outputIdx = argv.indexOf('--output')
    const wantWrite = argv.includes('--write')
    const wantYes = argv.includes('--yes')
    if (outputIdx >= 0) {
      const outPath = path.resolve(argv[outputIdx + 1])
      fs.writeFileSync(outPath, candidate.bytes)
      summary.candidate = outPath
      log2(`candidate=${outPath}`)
    } else if (wantWrite) {
      if (!wantYes) {
        summary.writeRequiresUserConfirm = true
        log2('writeRequiresUserConfirm=true (未执行：--write 须附 --yes，授权窗口仅限本票确认的目标地图)')
      } else {
        const mapId10 = projectConfig?.inject?.mapId
        summary.backup = writeBack(gilAdvPath, candidate.bytes, sourceAdvHash, mapId10)
        summary.writePerformed = true
        log2(`backup=${summary.backup}`)
        log2('writePerformed=true')
      }
    } else {
      summary.previewOnly = true
      log2('preview only; 使用 --output <file> 落盘候选（本轮只读，不写游戏文件）')
    }
    log2('editorOrGameValidation=not-performed')
    if (jsonAdv) process.stdout.write(prettyStableJson(summary))
    return
  }

  const args = parseArgs(argv)
  const gilPath = resolveGilPath(args, projectConfig)
  if (!fs.existsSync(gilPath) || !fs.statSync(gilPath).isFile()) {
    throw new Error(`[error] gil not found: ${gilPath}`)
  }
  const sourceBytes = new Uint8Array(fs.readFileSync(gilPath))
  const sourceHash = sha256(sourceBytes)
  const jsonMode = args.format === 'json'

  const log = (line: string) => (jsonMode ? console.error(line) : console.log(line))

  if (args.command === 'list') {
    const records = listUiRecords(sourceBytes)
    if (jsonMode) {
      process.stdout.write(prettyStableJson({ schemaVersion: 1, kind: 'ui-list', records }))
    } else {
      const kindOrder: Record<string, string> = {
        layout: '布局',
        asset: '素材',
        'asset-group': '素材组',
        template: '控件模板',
        instance: '控件实例',
        official: '官方预制控件',
        unknown: '其他'
      }
      for (const r of records)
        log(
          `${r.id} [${kindOrder[r.kind] ?? r.kind}] name=${r.name || '(空)'} parent=${r.parentId ?? '-'}`
        )
    }
    return
  }

  if (args.command === 'delete') {
    if (args.write && !args.yes) {
      throw new Error('[error] delete 是破坏性操作：--write 须附 --yes 确认（先不带 --write 预览 removed 清单）')
    }
    // 路由：悬浮交互页实体（t44 kind 组件）→ 整族删除；其余 → 单控件删除（--orphan-ok 允许无宿主孤儿）
    const parsedDel = parseRoot9(sourceBytes)
    const recDel = parsedDel.recordsById.get(args.targetId!)
    const isFloatingPageEntity = recDel !== undefined && recDel.compTypes.includes(44)
    const summary: Record<string, unknown> = {
      schemaVersion: 1,
      sourceSha256: sourceHash
    }
    let resultBytes: Uint8Array
    let removedIds: number[]
    if (isFloatingPageEntity) {
      const r = deleteFloatingPageFamily(sourceBytes, args.targetId!)
      resultBytes = r.bytes
      removedIds = r.removedIds
      summary.kind = 'ui-delete-family'
      summary.entityId = r.entityId
      summary.danglingContainerRefs = r.danglingContainerRefs
      summary.hostIds = r.hostIds
      summary.changed = r.changed
    } else {
      const r = deleteUiControl(sourceBytes, args.targetId!, { orphanOk: args.orphanOk })
      resultBytes = r.bytes
      removedIds = r.removedIds
      summary.kind = 'ui-delete'
    }
    summary.removedIds = removedIds
    summary.removedCount = removedIds.length
    const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
    log2(`removed=${removedIds.join(',')}`)
    log2(`removedCount=${removedIds.length}`)
    if (summary.danglingContainerRefs !== undefined) {
      log2(`danglingContainerRefs=${(summary.danglingContainerRefs as number[]).join(',') || '无'}`)
    }
    summary.candidateSha256 = sha256(resultBytes)
    log2(`candidateSha256=${summary.candidateSha256}`)
    if (args.outputPath) {
      summary.candidate = writeNew(args.outputPath, resultBytes)
      log2(`candidate=${summary.candidate}`)
    } else if (args.write) {
      const mapId = projectConfig?.inject?.mapId
      summary.backup = writeBack(gilPath, resultBytes, sourceHash, mapId)
      summary.writePerformed = true
      log2(`backup=${summary.backup}`)
      log2('writePerformed=true')
    } else {
      summary.previewOnly = true
      log2('preview only; use --write to apply after backup, or --output for a candidate')
    }
    if (jsonMode) process.stdout.write(prettyStableJson(summary))
    return
  }

  if (args.command === 'template') {
    if (args.templateSub === 'list') {
      const templates = listTemplates(sourceBytes)
      if (jsonMode) {
        process.stdout.write(
          prettyStableJson({ schemaVersion: 1, kind: 'ui-template-list', templates })
        )
      } else {
        for (const t of templates) log(`id=${t.id} name=${t.name} category=${t.category}`)
      }
    } else if (args.templateSub === 'create' && args.targetId !== undefined) {
      // 票05 波2 语义路径：官方单条/实例 → 模板（autoLibrary 由 kind 决定；队列规则见 info）
      const info = templateizeTargetInfo(sourceBytes, args.targetId)
      const autoLibrary = info.kind === 'input-box'
      if (info.kind !== 'custom-button' && info.kind !== 'input-box' && info.kind !== 'message-queue') {
        throw new Error(`[error] template create 暂不支持 kind=${info.kind}（无样本 fail-closed）`)
      }
      if (info.kind === 'message-queue') {
        if (info.role === 'instance') {
          // 补充2-6/10 字节级闭合：实例源（无样式/带样式树）→ 模板+重绑+模板侧树克隆
        } else if (info.role === 'official') {
          if (info.queueStyleCount > 0) {
            throw new Error(
              '[error] 官方×带样式队列模板化（轮63 三合一）仅记录级闭合，物理插入位单样本 open-item——CLI 暂不开放'
            )
          }
          // 补充2-2 字节级闭合：官方×无样式 → 模板+升格
        } else {
          throw new Error(`[error] template create 目标 role=${info.role} 不支持`)
        }
      }
      const result = createTemplateCandidate(sourceBytes, {
        targetId: args.targetId,
        autoLibrary
      })
      const summary: Record<string, unknown> = {
        schemaVersion: 1,
        kind: 'ui-templateize-candidate',
        sourceSha256: sourceHash,
        kindOf: info.kind,
        role: info.role,
        templateId: result.templateId,
        instanceId: result.instanceId,
        ...(result.libraryInstanceId !== undefined
          ? { libraryInstanceId: result.libraryInstanceId }
          : {})
      }
      const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
      log2(`kind=${info.kind}`)
      log2(`templateId=${result.templateId}`)
      log2(`instanceId=${result.instanceId}`)
      if (result.libraryInstanceId !== undefined)
        log2(`libraryInstanceId=${result.libraryInstanceId}`)
      summary.candidateSha256 = sha256(result.bytes)
      log2(`candidateSha256=${sha256(result.bytes)}`)
      if (args.outputPath) {
        summary.candidate = writeNew(args.outputPath, result.bytes)
        log2(`candidate=${summary.candidate}`)
      } else if (args.write) {
        const mapId = projectConfig?.inject?.mapId
        summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
        summary.writePerformed = true
        log2(`backup=${summary.backup}`)
        log2('writePerformed=true')
      } else {
        summary.previewOnly = true
        log2('preview only; use --write to apply after backup, or --output for a candidate')
      }
      if (jsonMode) process.stdout.write(prettyStableJson(summary))
      return
    } else if (args.templateSub === 'create') {
      const result = createUiTemplate(sourceBytes, {
        id: args.newId!,
        assetId: args.assetId!,
        ...(args.name !== undefined ? { name: args.name } : {}),
        ...(args.position !== undefined ? { position: args.position } : {}),
        ...(args.size !== undefined ? { size: args.size } : {})
      })
      const summary: Record<string, unknown> = {
        schemaVersion: 1,
        kind: 'ui-template-create',
        sourceSha256: sourceHash,
        templateId: result.templateId,
        instanceId: result.instanceId
      }
      const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
      log2(`templateId=${result.templateId}`)
      log2(`instanceId=${result.instanceId}`)
      summary.candidateSha256 = sha256(result.bytes)
      log2(`candidateSha256=${sha256(result.bytes)}`)
      if (args.outputPath) {
        summary.candidate = writeNew(args.outputPath, result.bytes)
        log2(`candidate=${summary.candidate}`)
      } else if (args.write) {
        const mapId = projectConfig?.inject?.mapId
        summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
        summary.writePerformed = true
        log2(`backup=${summary.backup}`)
        log2('writePerformed=true')
      } else {
        summary.previewOnly = true
        log2('preview only; use --write to apply after backup, or --output for a candidate')
      }
      if (jsonMode) process.stdout.write(prettyStableJson(summary))
      return
    } else if (args.templateSub === 'from-control') {
      const result = createClientControlTemplate(sourceBytes, {
        sourceId: args.targetId!,
        ...(args.newId !== undefined ? { templateId: args.newId } : {}),
        ...(args.name !== undefined ? { name: args.name } : {})
      })
      const summary: Record<string, unknown> = {
        schemaVersion: 1,
        kind: 'ui-client-template-from-control',
        sourceSha256: sourceHash,
        sourceId: result.sourceId,
        sourceKind: result.sourceKind,
        sourceName: result.sourceName,
        templateId: result.templateId,
        prefabIndex: result.templateId,
        seq: result.seq,
        previousMaxSeq: result.previousMaxSeq,
        name: result.name,
        recordIds: result.recordIds
      }
      const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
      log2(`sourceId=${result.sourceId}`)
      log2(`templateId=${result.templateId}`)
      log2(`seq=${result.seq}`)
      log2(`name=${result.name}`)
      summary.candidateSha256 = sha256(result.bytes)
      log2(`candidateSha256=${summary.candidateSha256}`)
      if (args.outputPath) {
        summary.candidate = writeNew(args.outputPath, result.bytes)
        log2(`candidate=${summary.candidate}`)
      } else if (args.write) {
        if (!args.yes) {
          summary.writeRequiresUserConfirm = true
          log2('writeRequiresUserConfirm=true (未执行：--write 须附 --yes)')
        } else {
          const mapId = projectConfig?.inject?.mapId
          summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
          summary.writePerformed = true
          log2(`backup=${summary.backup}`)
          log2('writePerformed=true')
        }
      } else {
        summary.previewOnly = true
        log2('preview only; use --write --yes to apply after backup, or --output for a candidate')
      }
      log2('editorOrGameValidation=not-performed')
      if (jsonMode) process.stdout.write(prettyStableJson(summary))
      return
    } else {
      // template clone
      const donorBytes = args.donorGilPath
        ? new Uint8Array(fs.readFileSync(path.resolve(args.donorGilPath)))
        : undefined
      const result = cloneTemplate(
        sourceBytes,
        args.targetId!,
        {
          id: args.newId!,
          ...(args.topLevel ? { parentId: 0 } : {}),   // --top-level ⇒ 删 f504，当成模板根
          ...(args.name !== undefined ? { name: args.name } : {})
        },
        donorBytes
      )
      const summary: Record<string, unknown> = {
        schemaVersion: 1,
        kind: 'ui-template-clone',
        sourceSha256: sourceHash,
        newId: result.id
      }
      const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
      log2(`newId=${result.id}`)
      summary.candidateSha256 = sha256(result.bytes)
      log2(`candidateSha256=${sha256(result.bytes)}`)
      if (args.outputPath) {
        summary.candidate = writeNew(args.outputPath, result.bytes)
        log2(`candidate=${summary.candidate}`)
      } else if (args.write) {
        const mapId = projectConfig?.inject?.mapId
        summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
        summary.writePerformed = true
        log2(`backup=${summary.backup}`)
        log2('writePerformed=true')
      } else {
        summary.previewOnly = true
        log2('preview only; use --write to apply after backup, or --output for a candidate')
      }
      if (jsonMode) process.stdout.write(prettyStableJson(summary))
    }
    return
  }

  if (args.command === 'variables') {
    const pages = listPageVariables(sourceBytes, args.pageId)
    if (jsonMode) {
      process.stdout.write(prettyStableJson({ schemaVersion: 1, kind: 'ui-variables-list', pages }))
    } else {
      for (const p of pages) {
        log(`悬浮交互页 ${p.recordId}「${p.pageName}」: ${p.variables.length} 个形式变量`)
        for (const v of p.variables) {
          log(`  [${v.index}] ${v.name} (${v.typeName})`)
        }
      }
      if (pages.length === 0) log('（无形式变量）')
    }
    return
  }

  if (args.command === 'states') {
    const states = listButtonStates(sourceBytes, args.targetId!)
    if (jsonMode) {
      process.stdout.write(
        prettyStableJson({
          schemaVersion: 1,
          kind: 'ui-button-states',
          buttonId: args.targetId,
          states
        })
      )
    } else {
      log(`按钮 ${args.targetId} 状态:`)
      for (const s of states) {
        log(`  ${s.stateName}: ${s.hasMaterial ? `素材组 ${s.materialGroupId}` : '未配置'}`)
      }
      if (states.length === 0) log('  （无 t50 状态块）')
    }
    return
  }

  if (args.command === 'create') {
    const createKind = args.createType
    const semanticAuto =
      createKind === 'custom-button' ||
      createKind === 'input-box' ||
      createKind === 'message-queue' ||
      createKind === 'tab' ||
      createKind === 'floating-page' ||
      createKind === 'layout' ||
      createKind === 'client-container' ||
      (createKind !== undefined && createKind.startsWith('client-'))
    const semanticOn =
      createKind !== undefined &&
      (createKind === 'textbox' || createKind === 'image' || createKind === 'tab') &&
      args.on !== undefined &&
      args.assetId === undefined
    if (createKind !== undefined && (semanticAuto || semanticOn)) {
      if (createKind === 'layout') {
        // 新建布局：克隆默认布局官方预置全集（轮1/2 双样本）；不落放置面
        if (args.on !== undefined || args.position !== undefined || args.size !== undefined) {
          throw new Error('[error] create --type layout 不接受 --on/--position/--size（布局非放置面控件）')
        }
        const result = createLayoutCandidate(sourceBytes, {
          ...(args.name !== undefined ? { name: args.name } : {}),
          ...(args.newId !== undefined ? { id: args.newId } : {})
        })
        const summary: Record<string, unknown> = {
          schemaVersion: 1,
          kind: 'ui-create-layout-candidate',
          sourceSha256: sourceHash,
          name: result.name,
          layoutId: result.layoutId,
          memberIds: result.memberIds,
          officialsCount: result.officialsCount
        }
        const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
        log2(`name=${result.name}`)
        log2(`layoutId=${result.layoutId}`)
        log2(`officialsCount=${result.officialsCount}`)
        log2(`memberIds=${result.memberIds.join(',')}`)
        summary.candidateSha256 = sha256(result.bytes)
        log2(`candidateSha256=${summary.candidateSha256}`)
        if (args.outputPath) {
          summary.candidate = writeNew(args.outputPath, result.bytes)
          log2(`candidate=${summary.candidate}`)
        } else if (args.write) {
          if (!args.yes) {
            // 真实写回只允许在用户确认目标/环境后执行（票05 安全门：SHA→候选→确认→写回→回读）
            summary.writeRequiresUserConfirm = true
            log2('writeRequiresUserConfirm=true (未执行：--write 须附 --yes，授权窗口仅限本票确认的目标地图)')
          } else {
            const mapId = projectConfig?.inject?.mapId
            summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
            summary.writePerformed = true
            log2(`backup=${summary.backup}`)
            log2('writePerformed=true')
          }
        } else {
          summary.previewOnly = true
          log2('preview only; 使用 --output <file> 落盘候选（本轮只读，不写游戏文件）')
        }
        log2('editorOrGameValidation=not-performed')
        if (jsonMode) process.stdout.write(prettyStableJson(summary))
        return
      }
      // 票10：floating-page（纯添加 3 条单条族，轮24 形态——旧 BUILTIN 为合并形态不再产出）
      // 与 tab（仅容器面）走专用引擎
      if (createKind === 'floating-page' || createKind === 'tab') {
        const parsed10 = parseRoot9(sourceBytes)
        let result10: { bytes: Uint8Array; summary: Record<string, unknown> }
        if (createKind === 'floating-page') {
          if (args.on !== undefined && args.on !== 'library') {
            throw new Error('[error] floating-page 放置面=界面控件组库（--on library，或省略）')
          }
          const r = createFloatingPageCandidate(sourceBytes, {
            ...(args.name !== undefined ? { name: args.name } : {}),
            ...(args.newId !== undefined ? { ids: idTripleCli(parsed10, args.newId) } : {})
          })
          result10 = {
            bytes: r.bytes,
            summary: {
              kind: 'ui-floating-page-create',
              entityId: r.entityId,
              containerId: r.containerId,
              closeButtonId: r.closeButtonId,
              note: '纯添加 3 条单条族（轮24）；富版组合走 container/tab/variable 命令'
            }
          }
        } else {
          if (args.on === undefined) {
            throw new Error('[error] tab 仅可放置于悬浮页容器（--on container:<ID> 或 悬浮页:<页>:<容器>）')
          }
          const surface10 = resolveSurfaceTarget(parsed10, args.on)
          if (surface10.kind !== 'container') {
            throw new Error('[error] tab 仅可放置于悬浮页容器（当前目标=非容器面）')
          }
          const r = createTabCandidate(sourceBytes, {
            containerId: surface10.containerId,
            ...(args.name !== undefined ? { name: args.name } : {}),
            ...(args.newId !== undefined ? { id: args.newId } : {})
          })
          result10 = {
            bytes: r.bytes,
            summary: { kind: 'ui-tab-create', tabId: r.tabId, pageCount: r.pageCount }
          }
        }
        const log10 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
        const summary10: Record<string, unknown> = {
          schemaVersion: 1,
          sourceSha256: sourceHash,
          ...result10.summary
        }
        for (const [k, v] of Object.entries(result10.summary)) log10(`${k}=${String(v)}`)
        summary10.candidateSha256 = sha256(result10.bytes)
        log10(`candidateSha256=${summary10.candidateSha256}`)
        if (args.outputPath) {
          summary10.candidate = writeNew(args.outputPath, result10.bytes)
          log10(`candidate=${summary10.candidate}`)
        } else if (args.write) {
          if (!args.yes) {
            summary10.writeRequiresUserConfirm = true
            log10('writeRequiresUserConfirm=true (未执行：--write 须附 --yes)')
          } else {
            summary10.backup = writeBack(gilPath, result10.bytes, sourceHash, projectConfig?.inject?.mapId)
            summary10.writePerformed = true
            log10(`backup=${summary10.backup}`)
            log10('writePerformed=true')
          }
        } else {
          summary10.previewOnly = true
          log10('preview only; 使用 --output <file> 落盘候选')
        }
        log10('editorOrGameValidation=not-performed')
        if (jsonMode) process.stdout.write(prettyStableJson(summary10))
        return
      }

      // 客户端控件（单控件挂容器节点）：--type client-<kind> --on container:<容器节点ID>
      if (createKind !== undefined && createKind.startsWith('client-') && createKind !== 'client-container') {
        const parsedCC = parseRoot9(sourceBytes)
        if (args.on === undefined) {
          throw new Error('[error] 客户端控件须用 --on container:<容器节点ID> 指定父容器')
        }
        const parts = args.on.split(':').map((x) => x.trim())
        if (parts[0] !== 'container' || parts.length < 2) {
          throw new Error('[error] 客户端控件只支持 --on container:<容器节点ID>')
        }
        const parentId = Number(parts[1])
        const parent = parsedCC.recordsById.get(parentId)
        if (!parent) throw new Error(`[error] 容器不存在: ${parentId}`)
        if (parent.kind !== 'client-container-node' && parent.kind !== 'client-container') {
          throw new Error(`[error] ${parentId} 不是客户端容器（kind=${parent.kind}）；可用 list --tree 查看`)
        }
        const resultCC = createClientControlCandidate(sourceBytes, {
          kind: createKind as ClientControlKind,
          surface: { kind: 'container', containerId: parentId },
          ...(args.newId !== undefined ? { id: args.newId } : {}),
          ...(args.name !== undefined ? { name: args.name } : {})
        })
        const summaryCC: Record<string, unknown> = {
          schemaVersion: 1,
          kind: 'ui-create-client-control-candidate',
          sourceSha256: sourceHash,
          kindOf: resultCC.kind,
          parentId: resultCC.parentId,
          newId: resultCC.newId,
          donorSource: resultCC.donorSource,
          donorSelfId: resultCC.donorSelfId
        }
        const logCC = (line: string) => (jsonMode ? console.error(line) : console.log(line))
        logCC(`kind=${resultCC.kind}`)
        logCC(`parentId=${resultCC.parentId}`)
        logCC(`newId=${resultCC.newId}`)
        logCC(`donor=${resultCC.donorSource} (${resultCC.donorSelfId}->${resultCC.newId})`)
        summaryCC.candidateSha256 = sha256(resultCC.bytes)
        logCC(`candidateSha256=${summaryCC.candidateSha256}`)
        if (args.outputPath) {
          summaryCC.candidate = writeNew(args.outputPath, resultCC.bytes)
          logCC(`candidate=${summaryCC.candidate}`)
        } else if (args.write) {
          if (!args.yes) {
            summaryCC.writeRequiresUserConfirm = true
            logCC('writeRequiresUserConfirm=true (未执行：--write 须附 --yes)')
          } else {
            summaryCC.backup = writeBack(gilPath, resultCC.bytes, sourceHash, projectConfig?.inject?.mapId)
            summaryCC.writePerformed = true
            logCC(`backup=${summaryCC.backup}`)
            logCC('writePerformed=true')
          }
        } else {
          summaryCC.previewOnly = true
          logCC('preview only; 使用 --output <file> 落盘候选（本轮只读，不写游戏文件）')
        }
        logCC('editorOrGameValidation=not-performed')
        if (jsonMode) process.stdout.write(prettyStableJson(summaryCC))
        return
      }

      // 空客户端控件容器（两件套：容器组 f502=23 + 容器节点 f502=86）——2026-10-23 hl 差分
      if (createKind === 'client-container') {
        // ClientUI 层级根（fam 87/88）预检：缺根时编辑器一开就自建两条根并丢弃容器子树（2026-10-29 事故）。
        // 与 create 合并：有 --system-donor 用指定 donor，否则用仓库默认 donor；都没有则 fail-closed。
        let containerBase: Uint8Array = sourceBytes
        const rootStatusCC = clientUiRootStatus(containerBase)
        let rootNoteCC = ''
        if (rootStatusCC.missing.length > 0) {
          const donor = args.systemDonorPath
            ? path.resolve(args.systemDonorPath)
            : path.resolve('resources/client-ui-root-donor.gil')
          if (!fs.existsSync(donor)) {
            throw new Error(
              '[error] 地图缺 ClientUI 层级根（fam 87/88：ClientUIRootHierarchyRoot / ' +
                'ClientUIPrototypeHierarchyRoot），编辑器打开会自建并丢弃容器子树。\n' +
                '  用 --system-donor <含根的图.gil> 指定 donor（默认 resources/client-ui-root-donor.gil 不存在）'
            )
          }
          const ensuredCC = ensureClientUiHierarchyRoots(containerBase, {
            donor: new Uint8Array(fs.readFileSync(donor))
          })
          containerBase = ensuredCC.bytes
          rootNoteCC =
            `clientUiRoots added=[${ensuredCC.added
              .map((item) => `${item.id}:${item.name}`)
              .join(',')}] donor=${donor}`
        }
        const parsedCC = parseRoot9(containerBase)
        const surfaceCC =
          args.on !== undefined ? resolveSurfaceTarget(parsedCC, args.on) : defaultCreateSurface()
        if (surfaceCC.kind !== 'layout') {
          throw new Error('[error] client-container 只支持 --on layout:<ID|名称>（容器本体挂在布局上）')
        }
        const resultCC = createClientContainerCandidate(containerBase, {
          surface: { kind: 'layout', layoutId: surfaceCC.layoutId },
          ...(args.newId !== undefined ? { id: args.newId } : {}),
          ...(args.name !== undefined ? { name: args.name } : {})
        })
        const summaryCC: Record<string, unknown> = {
          schemaVersion: 1,
          kind: 'ui-create-client-container-candidate',
          sourceSha256: sourceHash,
          surface: resultCC.surface,
          parentId: resultCC.parentId,
          containerId: resultCC.containerId,
          childId: resultCC.childId,
          templateGroupId: resultCC.templateGroupId,
          templateChildId: resultCC.templateChildId,
          donorSource: resultCC.donorSource,
          donorSelfId: resultCC.donorSelfId,
          donorChildId: resultCC.donorChildId
        }
        const logCC = (line: string) => (jsonMode ? console.error(line) : console.log(line))
        if (rootNoteCC) logCC(rootNoteCC)
        logCC('kind=client-container')
        logCC(`surface=${JSON.stringify(resultCC.surface)}`)
        logCC(`parentId=${resultCC.parentId}`)
        logCC(`containerId=${resultCC.containerId}`)
        logCC(`childId=${resultCC.childId}`)
        logCC(`templateGroupId=${resultCC.templateGroupId}`)
        logCC(`templateChildId=${resultCC.templateChildId}`)
        logCC(`donor=${resultCC.donorSource} (${resultCC.donorSelfId}+${resultCC.donorChildId})`)
        summaryCC.candidateSha256 = sha256(resultCC.bytes)
        logCC(`candidateSha256=${summaryCC.candidateSha256}`)
        if (args.outputPath) {
          summaryCC.candidate = writeNew(args.outputPath, resultCC.bytes)
          logCC(`candidate=${summaryCC.candidate}`)
        } else if (args.write) {
          if (!args.yes) {
            summaryCC.writeRequiresUserConfirm = true
            logCC('writeRequiresUserConfirm=true (未执行：--write 须附 --yes)')
          } else {
            const mapId = projectConfig?.inject?.mapId
            summaryCC.backup = writeBack(gilPath, resultCC.bytes, sourceHash, mapId)
            summaryCC.writePerformed = true
            logCC(`backup=${summaryCC.backup}`)
            logCC('writePerformed=true')
          }
        } else {
          summaryCC.previewOnly = true
          logCC('preview only; 使用 --output <file> 落盘候选（本轮只读，不写游戏文件）')
        }
        logCC('editorOrGameValidation=not-performed')
        if (jsonMode) process.stdout.write(prettyStableJson(summaryCC))
        return
      }

      // 票05 L2 语义面：官方单条 donor 装配（--on 放置面；--id 缺省=避让分配）
      const parsed = parseRoot9(sourceBytes)
      const surface =
        args.on !== undefined ? resolveSurfaceTarget(parsed, args.on) : defaultCreateSurface()
      if (
        args.text !== undefined ||
        args.fontSize !== undefined ||
        args.color !== undefined ||
        args.content !== undefined
      ) {
        throw new Error(
          '[error] create 本轮候选=编辑器默认形态（--text/--color/--font-size/' +
            '--content 需素材/内容载体 donor，尚未差分闭合，见 ' +
            '.scratch/ui-command-layer/issues/05 open-items）；' +
            '请先 create 默认控件，再用后续 edit/state/material 命令配置'
        )
      }
      const result = createUiCandidate(sourceBytes, {
        kind: createKind as CreateControlKind,
        surface,
        ...(args.newId !== undefined ? { id: args.newId } : {}),
        ...(args.name !== undefined ? { name: args.name } : {}),
        ...(args.position !== undefined ? { position: args.position } : {}),
        ...(args.size !== undefined ? { size: args.size } : {})
      })
      const summary: Record<string, unknown> = {
        schemaVersion: 1,
        kind: 'ui-create-candidate',
        sourceSha256: sourceHash,
        kindOf: result.kind,
        surface: result.surface,
        parentId: result.parentId,
        newId: result.newId,
        donorSource: result.donorSource,
        donorKind: result.donorKind,
        donorSelfId: result.donorSelfId,
        donorParentId: result.donorParentId,
        donorSurface: result.donorSurface,
        ...(result.donorFallback === true ? { donorFallback: true } : {}),
        ...(result.insertAfterId !== undefined ? { insertAfterId: result.insertAfterId } : {})
      }
      const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
      log2(`kind=${result.kind}`)
      log2(`surface=${JSON.stringify(result.surface)}`)
      log2(`parentId=${result.parentId}`)
      log2(`newId=${result.newId}`)
      log2(
        `donor=${result.donorSource} (${result.donorKind} ${result.donorSelfId}->${result.newId}` +
          `${result.donorFallback === true ? ', 容器donor跨面回退' : ''})`
      )
      summary.candidateSha256 = sha256(result.bytes)
      log2(`candidateSha256=${summary.candidateSha256}`)
      if (args.outputPath) {
        summary.candidate = writeNew(args.outputPath, result.bytes)
        log2(`candidate=${summary.candidate}`)
      } else if (args.write) {
        if (!args.yes) {
          // 真实写回只允许在用户确认目标/环境后执行（票05 安全门：SHA→候选→确认→写回→回读）
          summary.writeRequiresUserConfirm = true
          log2('writeRequiresUserConfirm=true (未执行：--write 须附 --yes，授权窗口仅限本票确认的目标地图/容器)')
        } else {
          const mapId = projectConfig?.inject?.mapId
          summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
          summary.writePerformed = true
          log2(`backup=${summary.backup}`)
          log2('writePerformed=true')
        }
      } else {
        summary.previewOnly = true
        log2('preview only; 使用 --output <file> 落盘候选（本轮只读，不写游戏文件）')
      }
      log2('editorOrGameValidation=not-performed')
      if (jsonMode) process.stdout.write(prettyStableJson(summary))
      return
    }
    if (args.createType === 'floating-page') {
      if (!args.rich) {
        throw new Error(
          '[error] 旧形态 createFloatingPage（非 rich）已弃用停用——rubik-game W1 事故根因：不注册控件组库（path=未归属）+假容器+悬空 t42 引用。规范路径：create --type floating-page --on library（轮24 三条单条族+入库注册）'
        )
      }
      const result = args.rich
        ? createFloatingPageRich(sourceBytes, {
            id: args.newId!,
            ...(args.name !== undefined ? { name: args.name } : {}),
            ...(args.variables ? { variables: args.variables } : {})
          })
        : createFloatingPage(sourceBytes, {
            id: args.newId!,
            ...(args.name !== undefined ? { name: args.name } : {})
          })
      const summary: Record<string, unknown> = {
        schemaVersion: 1,
        kind: 'ui-create-floating-page',
        sourceSha256: sourceHash,
        templateId: result.templateId,
        instanceId: result.instanceId,
        groupTemplateId: result.groupTemplateId,
        groupInstanceId: result.groupInstanceId
      }
      const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
      log2(`templateId=${result.templateId}`)
      log2(`instanceId=${result.instanceId}`)
      log2(`groupTemplateId=${result.groupTemplateId}`)
      log2(`groupInstanceId=${result.groupInstanceId}`)
      summary.candidateSha256 = sha256(result.bytes)
      log2(`candidateSha256=${sha256(result.bytes)}`)
      if (args.rich) {
        const rich = result as import('./gil_ui.js').RichFloatingPageCreateResult
        summary.kind = 'ui-create-floating-page-rich'
        summary.pageGroupIds = rich.pageGroupIds
        summary.tabContainerId = rich.tabContainerId
        summary.tabId = rich.tabId
        summary.stateGroupIds = rich.stateGroupIds
        log2(`pageGroupIds=${rich.pageGroupIds.join(',')}`)
        log2(`tabContainerId=${rich.tabContainerId}`)
        log2(`tabId=${rich.tabId}`)
        log2(`stateGroupIds=${rich.stateGroupIds.join(',')}`)
      }
      if (args.outputPath) {
        summary.candidate = writeNew(args.outputPath, result.bytes)
        log2(`candidate=${summary.candidate}`)
      } else if (args.write) {
        const mapId = projectConfig?.inject?.mapId
        summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
        summary.writePerformed = true
        log2(`backup=${summary.backup}`)
        log2('writePerformed=true')
      } else {
        summary.previewOnly = true
        log2('preview only; use --write to apply after backup, or --output for a candidate')
      }
      if (jsonMode) process.stdout.write(prettyStableJson(summary))
      return
    }
    // 剩余可到达 = legacy image（带 --asset 且无 --on）或 legacy textbox/interactive-button
    if (
      args.createType !== 'image' &&
      args.createType !== 'textbox' &&
      args.createType !== 'interactive-button'
    ) {
      throw new Error(`[error] create kind 未支持（无 legacy/语义路径）: ${String(args.createType)}`)
    }
    const legacyType = args.createType
    const result =
      legacyType === 'image'
        ? createUiImageControl(sourceBytes, {
            id: args.newId!,
            assetId: args.assetId!,
            ...(args.layoutId !== undefined ? { layoutId: args.layoutId } : {}),
            ...(args.name !== undefined ? { name: args.name } : {}),
            ...(args.position !== undefined ? { position: args.position } : {}),
            ...(args.size !== undefined ? { size: args.size } : {})
          })
        : createUiControl(sourceBytes, {
            type: legacyType,
            id: args.newId!,
            ...(args.name !== undefined ? { name: args.name } : {}),
            ...(args.content !== undefined ? { content: args.content } : {}),
            ...(args.position !== undefined ? { position: args.position } : {}),
            ...(args.size !== undefined ? { size: args.size } : {})
          })
    const summary: Record<string, unknown> = {
      schemaVersion: 1,
      kind: 'ui-create',
      sourceSha256: sourceHash,
      newId: result.id
    }
    const log2 = (line: string) => (jsonMode ? console.error(line) : console.log(line))
    log2(`newId=${result.id}`)
    summary.candidateSha256 = sha256(result.bytes)
    log2(`candidateSha256=${sha256(result.bytes)}`)
    if (args.outputPath) {
      summary.candidate = writeNew(args.outputPath, result.bytes)
      log2(`candidate=${summary.candidate}`)
    } else if (args.write) {
      const mapId = projectConfig?.inject?.mapId
      summary.backup = writeBack(gilPath, result.bytes, sourceHash, mapId)
      summary.writePerformed = true
      log2(`backup=${summary.backup}`)
      log2('writePerformed=true')
    } else {
      summary.previewOnly = true
      log2('preview only; use --write to apply after backup, or --output for a candidate')
    }
    if (jsonMode) process.stdout.write(prettyStableJson(summary))
    return
  }

  let candidate: Uint8Array
  const summary: Record<string, unknown> = {
    schemaVersion: 1,
    kind: `ui-${args.command}`,
    sourceSha256: sourceHash
  }

  // update 组合参数修复（2026-10-14）：--text=--content 别称已在解析期归一；此前带
  // --font-size/--align/--color/--asset 的 update 走专用分支时，content/position/size/name 被静默丢弃
  const restUpdateOptions = (): UiUpdateOptions | undefined => {
    const options: UiUpdateOptions = {
      ...(args.name !== undefined ? { name: args.name } : {}),
      ...(args.content !== undefined ? { content: args.content } : {}),
      ...(args.position !== undefined ? { position: args.position } : {}),
      ...(args.size !== undefined ? { size: args.size } : {})
    }
    return Object.keys(options).length > 0 ? options : undefined
  }

  if (args.command === 'clone') {
    const donorBytes = args.donorGilPath
      ? new Uint8Array(fs.readFileSync(path.resolve(args.donorGilPath)))
      : undefined
    // --on container:<容器节点ID>：克隆到指定父容器下（缺省=跟 donor 一样在布局下）
    let cloneParent: number | undefined
    if (args.on !== undefined) {
      const parts = args.on.split(':').map((x) => x.trim())
      if (parts[0] !== 'container' || parts.length < 2) {
        throw new Error('[error] clone --on 只支持 container:<容器节点ID>')
      }
      cloneParent = Number(parts[1])
    }
    const result = cloneUiControl(
      sourceBytes,
      args.targetId!,
      {
        id: args.newId!,
        ...(cloneParent !== undefined ? { parentId: cloneParent } : {}),
        ...(args.name !== undefined ? { name: args.name } : {}),
        ...(args.content !== undefined ? { content: args.content } : {}),
        ...(args.position !== undefined ? { position: args.position } : {}),
        ...(args.size !== undefined ? { size: args.size } : {})
      },
      donorBytes
    )
    candidate = result.bytes
    summary.newId = result.id
    if (donorBytes) summary.donorGil = args.donorGilPath
    log(`newId=${result.id}`)
  } else if (args.command === 'update' && (args.fontSize !== undefined || args.align !== undefined)) {
    // 票06：文本样式定点编辑（f19 字号/对齐；队列内容对齐 f68）
    const info = templateizeTargetInfo(sourceBytes, args.targetId!)
    const textKinds = ['textbox', 'input-box']
    if (!textKinds.includes(info.kind) && info.kind !== 'message-queue') {
      throw new Error(`[error] update --font-size/--align 支持 kind=textbox/input-box/message-queue，目标=${info.kind}`)
    }
    if (args.fontSize !== undefined && !textKinds.includes(info.kind)) {
      throw new Error('[error] --font-size 仅支持 textbox/input-box（队列字号在样式成员文本框上编辑）')
    }
    const options: UiUpdateOptions = {
      textStyle: {
        ...(args.fontSize !== undefined ? { fontSize: args.fontSize } : {}),
        ...(args.align !== undefined ? { align: args.align } : {})
      },
      ...(restUpdateOptions() ?? {})
    }
    const result = updateUiControl(sourceBytes, args.targetId!, options)
    candidate = result.bytes
    summary.changed = result.changed
    log(`changed=${result.changed.join(',')}`)
  } else if (args.command === 'update' && args.color !== undefined) {
    const info = templateizeTargetInfo(sourceBytes, args.targetId!)
    if (info.kind === 'textbox' || info.kind === 'input-box') {
      // 票06：文字颜色 f19.f510（0xFFRRGGBB）；组合参数（name/content/position/size）一并生效
      const options: UiUpdateOptions = {
        textStyle: { color: args.color },
        ...(restUpdateOptions() ?? {})
      }
      const result = updateUiControl(sourceBytes, args.targetId!, options)
      candidate = result.bytes
      summary.changed = result.changed
      log(`changed=${result.changed.join(',')}`)
    } else {
      // 素材颜色（含分类副本的所有图元组）；组合参数在结果上继续定点编辑
      const argb = cssColorToArgb(args.color, 1)
      const colored = setAssetColor(sourceBytes, args.targetId!, argb)
      candidate = colored.bytes
      summary.changedIds = colored.changedIds
      log(`changedIds=${colored.changedIds.join(',')}`)
      const rest = restUpdateOptions()
      if (rest) {
        const result = updateUiControl(candidate, args.targetId!, rest)
        candidate = result.bytes
        summary.changed = result.changed
        log(`changed=${result.changed.join(',')}`)
      }
    }
  } else if (args.assetId !== undefined) {
    // 改素材引用（模板会同步所有实例）；组合参数在结果上继续定点编辑
    const result = updateUiAssetReference(sourceBytes, args.targetId!, args.assetId)
    candidate = result.bytes
    summary.changedIds = result.changedIds
    log(`changedIds=${result.changedIds.join(',')}`)
    const rest = restUpdateOptions()
    if (rest) {
      const extra = updateUiControl(candidate, args.targetId!, rest)
      candidate = extra.bytes
      summary.changed = extra.changed
      log(`changed=${extra.changed.join(',')}`)
    }
  } else {
    const options: UiUpdateOptions = {
      ...(args.name !== undefined ? { name: args.name } : {}),
      ...(args.content !== undefined ? { content: args.content } : {}),
      ...(args.position !== undefined ? { position: args.position } : {}),
      ...(args.size !== undefined ? { size: args.size } : {})
    }
    const result = updateUiControl(sourceBytes, args.targetId!, options)
    candidate = result.bytes
    summary.changed = result.changed
    log(`changed=${result.changed.join(',')}`)
  }

  summary.candidateSha256 = sha256(candidate)
  log(`candidateSha256=${sha256(candidate)}`)

  if (args.outputPath) {
    summary.candidate = writeNew(args.outputPath, candidate)
    log(`candidate=${summary.candidate}`)
  } else if (args.write) {
    const mapId = projectConfig?.inject?.mapId
    summary.backup = writeBack(gilPath, candidate, sourceHash, mapId)
    summary.writePerformed = true
    log(`backup=${summary.backup}`)
    log('writePerformed=true')
  } else {
    summary.previewOnly = true
    log('preview only; use --write to apply after backup, or --output for a candidate')
  }
  log(
    'editorOrGameValidation=not-performed; editor memory ignores disk writes, reload map before saving'
  )
  if (jsonMode) process.stdout.write(prettyStableJson(summary))
}

export async function runAssetsUi(
  argv: readonly string[] = process.argv.slice(2),
  projectConfig?: GstsConfig
): Promise<void> {
  await execute(argv, projectConfig)
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  runAssetsUi().catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : String(error))
    process.exitCode = 1
  })
}
