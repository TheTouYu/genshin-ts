import path from 'node:path'

import ts from 'typescript'

import { CLIENT_F_GLOBAL_NAME_BY_SUB_TYPE } from '../../definitions/client_graph_modes.js'

/**
 * 编译期护栏：plain `if` 在未被语句级转换的上下文里依赖 DSL 节点句柄 → 报错。
 *
 * 背景（2026-12-09 真机事故）
 * --------------------------
 * Stage 1（ts_to_gs）只对下列上下文做语句级转换：
 *   - g.server().on(...) / 客户端 on(...) 的事件 handler 体
 *   - gstsServer* / gstsClient* 顶层函数体
 *   - g.defineComposite(...).build 体
 *   - f.doubleBranch / f.fork 的箭头参数
 *   - setTimeout/setInterval 回调、列表方法（.forEach 等）回调
 * 普通 helper 函数体、以及手写的 f.listIterationLoop / f.finiteLoop 回调体里的 if
 * 会原样留在 .gs.ts（保持 JS 语义）。
 *
 * Stage 2（gs_to_ir）是执行 .gs.ts 来建图：plain if 在构建期作为普通 JS 执行，
 * 条件拿到的是 IR 句柄对象（恒 truthy）⇒ 只物化 then 分支，条件节点整棵丢失且没有任何报错。
 * 真机实证（examples/tetris-lobby）：21 个 helper/回调 if 全部被吞，IR double_branch 数
 * 恰好等于显式 f.doubleBranch 调用数（52），fullPairs 恒 4、coopVotes 恒 +1、大厅跳票。
 *
 * 判定口径（只抓危险形态，不误报普通 JS 分支）
 * --------------------------------------------
 * 扫描转换后的 AST（plain if 只剩未被转换的部分），对每个 if：
 *   1. 条件子树里出现 DSL 句柄调用：f.xxx(...) / gsts.f.xxx(...) / 客户端 gsts.f<Mode>.xxx(...)；
 *   2. 或条件子树调用了本地 helper，而该 helper 的返回值依赖 DSL 句柄（一层/递归解析）。
 * 编译期常量、普通 JS 值上的 if（条件里没有上述依赖）保持合法——它们本来就是构建期 JS 分支。
 *
 * 误报逃生口：在 if 前一行写注释 // @gsts:allow-plain-if
 *（例如条件确实与 IR 句柄无关、但恰好调用了名为 f 的普通对象）。
 */

const GSTS_ROOT_IDENTIFIERS = new Set(['gsts', '__gsts'])

/** DSL 句柄对象的合法来源：f / gsts.f / gsts.fServer / 客户端 gsts.f<Mode> / globalThis.gsts.f */
const F_OBJECT_PROPERTY_NAMES = new Set<string>([
  'f',
  'fServer',
  ...Object.values(CLIENT_F_GLOBAL_NAME_BY_SUB_TYPE)
])

const SUPPRESS_COMMENT = '@gsts:allow-plain-if'

type Offence = {
  file: ts.SourceFile
  line: number
  column: number
  context: string
}

function isFObjectExpression(expr: ts.Expression): boolean {
  // helper / 回调的惯例参数名：f（也接受 fServer）
  if (ts.isIdentifier(expr)) {
    return expr.text === 'f' || expr.text === 'fServer'
  }
  if (!ts.isPropertyAccessExpression(expr)) return false
  if (!F_OBJECT_PROPERTY_NAMES.has(expr.name.text)) return false
  const root = expr.expression
  if (ts.isIdentifier(root)) return GSTS_ROOT_IDENTIFIERS.has(root.text)
  if (
    ts.isPropertyAccessExpression(root) &&
    ts.isIdentifier(root.expression) &&
    root.expression.text === 'globalThis' &&
    root.name.text === 'gsts'
  ) {
    return true
  }
  return false
}

type LocalFunctionResolver = {
  /** 顶层 function 声明 + const fn/arrow 初始化 */
  functions: Map<string, ts.FunctionLikeDeclaration>
  /** 正在解析中的函数名（防递归） */
  visiting: Set<string>
}

function collectLocalFunctions(file: ts.SourceFile): LocalFunctionResolver {
  const functions = new Map<string, ts.FunctionLikeDeclaration>()
  for (const stmt of file.statements) {
    if (ts.isFunctionDeclaration(stmt) && stmt.name) {
      functions.set(stmt.name.text, stmt)
      continue
    }
    if (!ts.isVariableStatement(stmt)) continue
    for (const decl of stmt.declarationList.declarations) {
      if (!ts.isIdentifier(decl.name)) continue
      const init = decl.initializer
      if (init && (ts.isArrowFunction(init) || ts.isFunctionExpression(init))) {
        functions.set(decl.name.text, init)
      }
    }
  }
  return { functions, visiting: new Set() }
}

/** 遍历表达式子树；遇到嵌套函数字面量不深入（它们不是当前条件的求值路径）。 */
function findDslDependencyInExpression(
  expr: ts.Expression | undefined,
  resolver: LocalFunctionResolver
): boolean {
  if (!expr) return false
  let found = false
  const visit = (cur: ts.Node): void => {
    if (found) return
    if (ts.isFunctionLike(cur)) return
    if (
      ts.isCallExpression(cur) &&
      ts.isPropertyAccessExpression(cur.expression) &&
      isFObjectExpression(cur.expression.expression)
    ) {
      found = true
      return
    }
    if (ts.isCallExpression(cur) && ts.isIdentifier(cur.expression)) {
      if (functionReturnsDslHandle(cur.expression.text, resolver)) {
        found = true
        return
      }
    }
    ts.forEachChild(cur, visit)
  }
  visit(expr)
  return found
}

function functionReturnsDslHandle(name: string, resolver: LocalFunctionResolver): boolean {
  const fn = resolver.functions.get(name)
  if (!fn) return false
  if (resolver.visiting.has(name)) return false
  resolver.visiting.add(name)
  try {
    const body = fn.body
    if (!body) return false
    if (!ts.isBlock(body)) {
      return findDslDependencyInExpression(body, resolver)
    }
    // 只看返回表达式：返回 DSL 句柄的 helper 才能让 plain if 的条件恒 truthy
    let found = false
    const visit = (cur: ts.Node): void => {
      if (found) return
      if (ts.isFunctionLike(cur) && cur !== fn) return
      if (ts.isReturnStatement(cur)) {
        if (findDslDependencyInExpression(cur.expression, resolver)) found = true
        return
      }
      ts.forEachChild(cur, visit)
    }
    visit(body)
    return found
  } finally {
    resolver.visiting.delete(name)
  }
}

function conditionDependsOnDsl(condition: ts.Expression, resolver: LocalFunctionResolver): boolean {
  return findDslDependencyInExpression(condition, resolver)
}

function getRelativeFileName(file: ts.SourceFile): string {
  const abs = path.resolve(file.fileName)
  const rel = path.relative(process.cwd(), abs)
  if (!rel || rel.startsWith('..')) return abs.split(path.sep).join('/')
  return rel.split(path.sep).join('/')
}

function firstLine(text: string): string {
  const index = text.indexOf(String.fromCharCode(10))
  return index >= 0 ? text.slice(0, index) : text
}

function truncateText(text: string, max = 60): string {
  const flat = firstLine(text).trim()
  return flat.length > max ? flat.slice(0, max - 1) + '…' : flat
}

function describeCallback(
  fn: ts.ArrowFunction | ts.FunctionExpression,
  file: ts.SourceFile
): string {
  const parent = fn.parent
  if (parent) {
    if (ts.isCallExpression(parent)) {
      const calleeText = parent.expression.getText(file)
      if (calleeText === 'on' || calleeText.endsWith('.on') || calleeText.endsWith('.onSignal')) {
        const eventArg = parent.arguments[0]
        const eventName = eventArg
          ? ts.isStringLiteralLike(eventArg)
            ? "'" + eventArg.text + "'"
            : truncateText(eventArg.getText(file))
          : '<dynamic>'
        return 'event handler for ' + eventName
      }
      return 'callback passed to ' + truncateText(calleeText) + '(...)'
    }
    if (ts.isPropertyAssignment(parent) || ts.isPropertyDeclaration(parent)) {
      return 'callback bound to ' + truncateText(parent.name.getText(file))
    }
    if (ts.isVariableDeclaration(parent) && ts.isIdentifier(parent.name)) {
      return 'function ' + parent.name.text
    }
  }
  return 'anonymous callback'
}

function describeEnclosingContext(node: ts.IfStatement, file: ts.SourceFile): string {
  const frames: string[] = []
  let cur: ts.Node | undefined = node.parent
  while (cur && !ts.isSourceFile(cur) && frames.length < 4) {
    if (ts.isFunctionDeclaration(cur)) {
      frames.push(cur.name ? 'function ' + cur.name.text : 'anonymous function')
    } else if (ts.isMethodDeclaration(cur)) {
      frames.push('method ' + truncateText(cur.name.getText(file)))
    } else if (ts.isArrowFunction(cur) || ts.isFunctionExpression(cur)) {
      frames.push(describeCallback(cur, file))
    } else if (ts.isConstructorDeclaration(cur)) {
      frames.push('constructor')
    }
    cur = cur.parent
  }
  if (frames.length === 0) return 'file top level'
  const inner = frames[0]
  if (frames.length === 1) return inner
  return inner + ' (enclosing: ' + frames.slice(1).reverse().join(' → ') + ')'
}

function hasSuppressComment(file: ts.SourceFile, node: ts.IfStatement): boolean {
  const text = file.getFullText()
  const ranges = [
    ...(ts.getLeadingCommentRanges(text, node.getFullStart()) ?? []),
    ...(ts.getTrailingCommentRanges(text, node.getEnd()) ?? [])
  ]
  return ranges.some((range) => text.slice(range.pos, range.end).includes(SUPPRESS_COMMENT))
}

function collectPlainDslIfs(file: ts.SourceFile, transformed: ts.SourceFile): Offence[] {
  const resolver = collectLocalFunctions(file)
  const offences: Offence[] = []
  const visit = (node: ts.Node): void => {
    if (
      ts.isIfStatement(node) &&
      node.pos >= 0 && // 保留源码位置的才是用户写的 plain if；编译期合成节点不报
      conditionDependsOnDsl(node.expression, resolver) &&
      !hasSuppressComment(file, node)
    ) {
      const { line, character } = file.getLineAndCharacterOfPosition(node.getStart(file))
      offences.push({
        file,
        line: line + 1,
        column: character + 1,
        context: describeEnclosingContext(node, file)
      })
    }
    ts.forEachChild(node, visit)
  }
  visit(transformed)
  return offences
}

function buildMessage(offences: Offence[]): string {
  const first = offences[0]
  const fileName = getRelativeFileName(first.file)
  const lines: string[] = [
    '[error] GSTS-DSL-PLAIN-IF-SWALLOWED: ' +
      offences.length +
      ' plain if statement(s) depend on DSL node handles but are NOT converted to branch nodes (' +
      fileName +
      ').',
    '  Why: stage 2 (gs_to_ir) builds the graph by executing the emitted .gs.ts, so a plain if runs as',
    '  ordinary JavaScript there; a DSL handle is a truthy object, hence only the then branch is',
    '  materialized and the condition node is silently dropped. Real-device incident 2026-12-09:',
    '  21 helper / loop-callback ifs swallowed -> fullPairs stuck at 4, lobby skipped voting.',
    '  Fix: rewrite the branch as f.doubleBranch(cond, () => { then }, () => { else }), or move the',
    '  logic into an event handler / f.doubleBranch / f.fork callback body, where statement-level if',
    '  conversion applies. Plain ifs on compile-time JS values are fine.',
    '  Occurrences:'
  ]
  for (const offence of offences) {
    lines.push(
      '  - ' +
        getRelativeFileName(offence.file) +
        ':' +
        offence.line +
        ':' +
        offence.column +
        ' — ' +
        offence.context
    )
  }
  lines.push(
    '  False-positive escape hatch: add a leading comment  // ' +
      SUPPRESS_COMMENT +
      '  above the if.'
  )
  return lines.join(String.fromCharCode(10))
}

/**
 * 扫描 Stage 1 输出：发现「未被语句级转换、但条件依赖 DSL 节点句柄」的 plain if 就立刻失败。
 *
 * @param file        原始 TS SourceFile（用于定位/读取注释）
 * @param transformed transformToGs 输出（保留源码位置的 plain if 即未被转换的）
 */
export function assertNoUnconvertedDslBranches(
  file: ts.SourceFile,
  transformed: ts.SourceFile
): void {
  const offences = collectPlainDslIfs(file, transformed)
  if (offences.length === 0) return
  throw new Error(buildMessage(offences))
}
