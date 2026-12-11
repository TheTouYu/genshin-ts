import type { GstsConfig } from '../compiler/gsts_config.js'
import {
  unprovenOuterSystemReport,
  type UnprovenOuterSystemReport,
  type UnprovenOuterSystemId
} from './gil_outer_systems.js'
import { prettyStableJson } from './static_assembly/json.js'

/**
 * `assets:giftboxes` / `assets:settlement` 的 fail-closed 命令面。
 *
 * 这两个外围系统的 wire root 在本地全部样本里都没有非默认证据（见 gil_outer_systems.ts 的
 * unprovenOuterSystemReport 与 .scratch/external/EVIDENCE.json），因此命令**不做任何读写**，
 * 统一返回明确错误码：
 *   - 礼盒   → E_GIFTBOX_WIRE_UNPROVEN
 *   - 结算   → E_SETTLEMENT_WIRE_UNPROVEN
 *
 * 一旦用户提供编辑器配置后的样本，这两个命令应替换为真正的 read/write（与 assets:achievements
 * 同一套 --spec/--write/备份/Temp 同步语义），不要在这里补占位写路径。
 */

type UnprovenArgs = { format: 'text' | 'json'; help: boolean }

function usage(system: UnprovenOuterSystemId, code = 1): never {
  const name = system === 'giftboxes' ? 'assets:giftboxes' : 'assets:settlement'
  const text = [
    'usage:',
    `  gsts ${name} [--format text|json]`,
    '',
    '状态：not-supported（本地无该外围系统的非默认 wire 样本，禁止猜字段）。',
    `错误码：${unprovenOuterSystemReport(system).code}`,
    '--format json 时 stdout 输出结构化缺口报告，退出码仍为 1。'
  ].join('\n')
  if (code === 0) {
    console.log(text)
    process.exit(0)
  }
  console.error(text)
  process.exit(code)
}

function parseArgs(system: UnprovenOuterSystemId, argv: readonly string[]): UnprovenArgs {
  let format: 'text' | 'json' = 'text'
  let help = false
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]
    if (arg === '--format') {
      const value = argv[++i]
      if (value !== 'text' && value !== 'json') usage(system)
      format = value
    } else if (arg === '--help' || arg === '-h') {
      help = true
    } else if (arg === 'list' || arg === 'read' || arg === 'apply' || arg === 'write') {
      // 命令名本身不影响结论：没有 wire 就没有读写语义。
      continue
    } else {
      usage(system)
    }
  }
  return { format, help }
}

function printReport(system: UnprovenOuterSystemId, report: UnprovenOuterSystemReport): void {
  if (system === 'giftboxes') {
    console.error('[error] ' + report.code + ': 奇域礼盒 wire 无样本，not-supported')
  } else {
    console.error('[error] ' + report.code + ': 关卡结算设置 wire 无样本，not-supported')
  }
  console.error(report.reason)
  for (const line of report.evidence) console.error('  - ' + line)
  console.error('next: ' + report.nextStep)
}

export async function runAssetsUnproven(
  system: UnprovenOuterSystemId,
  argv: readonly string[] = process.argv.slice(2),
  _cfg?: GstsConfig
): Promise<void> {
  const args = parseArgs(system, argv)
  if (args.help) usage(system, 0)
  const report = unprovenOuterSystemReport(system)
  process.exitCode = 1
  if (args.format === 'json') {
    process.stdout.write(prettyStableJson(report))
    return
  }
  printReport(system, report)
}
