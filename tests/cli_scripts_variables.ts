// 脚本变量（f50 条目 f7/f8，客户端控件ID）解析/写入/读回单测。
// 真机依据（2026-12-04 GF验收01 B2 快照）：编辑器给每个变量写两份相同的 f7/f8 消息；
// 单变量 44B，f3=3，f4.f102.f1=prefabIndex。FD-0001：这个值是模板索引，不是运行时 ID。
// 运行：npx tsx tests/cli_scripts_variables.ts   （纯内存 + evidence 真图副本，不写盘）
import fs from 'node:fs'
import path from 'node:path'

import {
  parseScriptRegistry,
  registerScriptInPayload,
  scriptVariableFieldOf,
  setScriptVariablesInPayload,
  SCRIPT_VARIABLE_KIND_CLIENT_CONTROL
} from '../src/cli/gil_scripts.js'
import { emitWireMessage, parseWireMessage } from '../src/cli/static_assembly/wire.js'

const REPO = path.resolve(import.meta.dirname, '..')
const FIXTURE = path.join(
  REPO,
  'evidence',
  '2026-12-04-script-variables',
  'raw',
  'testbed-before.gil'
)

let failed = 0
function check(name: string, ok: boolean, detail?: string): void {
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ` | ${detail}` : ''}`)
  if (!ok) failed++
}

function toHex(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString('hex')
}

// 编辑器真机样本里 probe_text=1073742504 的 44B 变量消息（逐字节黄金值）。
const GOLDEN_PROBE_TEXT =
  '120a70726f62655f74657874180322160802100122070801a206020803b2060608a885808004380640065016'

// ① 单变量写入与编辑器逐字节一致
const probeField = scriptVariableFieldOf({ name: 'probe_text', prefabIndex: 1073742504 })
check('variable field number is 7', probeField.number === 7)
check(
  'single-variable message matches editor bytes',
  toHex(probeField.value as Uint8Array) === GOLDEN_PROBE_TEXT,
  toHex(probeField.value as Uint8Array).slice(0, 20) + '...'
)

// ② 空登记表上 register + variables → 解析回读
const emptyRegistry = emitWireMessage([
  { number: 9, wire: 2, value: emitWireMessage([{ number: 501, wire: 0, value: 1 }]) },
  { number: 50, wire: 2, value: emitWireMessage([{ number: 2, wire: 0, value: 1 }]) }
])
const registered = registerScriptInPayload(emptyRegistry, {
  name: 'hud',
  filePath: 'lua/hud.lua',
  source: 'print("[hud]")\n',
  variables: [
    { name: 'hud_score_text', prefabIndex: 100001 },
    { name: 'hud_wave_banner', prefabIndex: 1073742504 }
  ]
})
const regParsed = parseScriptRegistry(registered.payload)
check('registered entry readable', regParsed.length === 1 && regParsed[0]!.name === 'hud')
check(
  'registered variables parsed',
  regParsed[0]?.variables.length === 2 &&
    regParsed[0]!.variables[0]!.name === 'hud_score_text' &&
    regParsed[0]!.variables[0]!.prefabIndex === 100001 &&
    regParsed[0]!.variables[1]!.prefabIndex === 1073742504
)
check(
  'registered variable kind = 3',
  regParsed[0]?.variables.every((v) => v.kind === SCRIPT_VARIABLE_KIND_CLIENT_CONTROL) === true
)

// ③ 条目内 f7/f8 是同一字节的两份（编辑器形态）
const top = parseWireMessage(registered.payload)!
const container = parseWireMessage(top.find((f) => f.number === 50)!.value as Uint8Array)!
const entryBody = parseWireMessage(container.find((f) => f.number === 1)!.value as Uint8Array)!
const varFields = entryBody.filter((f) => f.number === 7 || f.number === 8)
check('register writes 4 variable fields (2 vars x f7/f8)', varFields.length === 4)
check(
  'f7/f8 pairs carry identical bytes',
  varFields.length === 4 &&
    toHex(varFields[0]!.value as Uint8Array) === toHex(varFields[1]!.value as Uint8Array) &&
    toHex(varFields[2]!.value as Uint8Array) === toHex(varFields[3]!.value as Uint8Array)
)

// ④ set：整体替换变量，其它字段保留
const replaced = setScriptVariablesInPayload(registered.payload, {
  name: 'hud',
  variables: [{ name: 'only_one', prefabIndex: 42 }]
})
const replacedEntry = parseScriptRegistry(replaced.payload)[0]!
check(
  'set replaces variable set',
  replacedEntry.variables.length === 1 && replacedEntry.variables[0]!.name === 'only_one'
)
const replacedBody = parseWireMessage(
  parseWireMessage(
    parseWireMessage(replaced.payload)!.find((f) => f.number === 50)!.value as Uint8Array
  )!.find((f) => f.number === 1)!.value as Uint8Array
)!
check(
  'set keeps source field',
  replacedBody.some(
    (f) => f.number === 5 && String(new TextDecoder().decode(f.value as Uint8Array)).includes('print')
  )
)
check(
  'set keeps name/path fields',
  replacedBody.filter((f) => f.number === 2 || f.number === 3).length === 2
)

// ⑤ clear：清空变量
const cleared = setScriptVariablesInPayload(replaced.payload, { name: 'hud', variables: [] })
const clearedEntry = parseScriptRegistry(cleared.payload)[0]!
check('clear removes variables', clearedEntry.variables.length === 0)
const clearedBody = parseWireMessage(
  parseWireMessage(
    parseWireMessage(cleared.payload)!.find((f) => f.number === 50)!.value as Uint8Array
  )!.find((f) => f.number === 1)!.value as Uint8Array
)!
check('clear removes f7/f8 fields', !clearedBody.some((f) => f.number === 7 || f.number === 8))

// ⑥ fail-closed：条目里存在非 kind=3 的变量时拒绝改写
const alienVar = emitWireMessage([
  { number: 2, wire: 2, value: new TextEncoder().encode('alien') },
  { number: 3, wire: 0, value: 9 },
  { number: 4, wire: 2, value: emitWireMessage([]) }
])
const alienRegistry = emitWireMessage([
  {
    number: 50,
    wire: 2,
    value: emitWireMessage([
      {
        number: 1,
        wire: 2,
        value: emitWireMessage([
          { number: 1, wire: 0, value: 1073741825 },
          { number: 2, wire: 2, value: new TextEncoder().encode('alien') },
          { number: 3, wire: 2, value: new TextEncoder().encode('default_import_file/lua/alien.lua') },
          { number: 7, wire: 2, value: alienVar },
          { number: 8, wire: 2, value: alienVar }
        ])
      },
      { number: 2, wire: 0, value: 1 }
    ])
  }
])
let alienErr = ''
try {
  setScriptVariablesInPayload(alienRegistry, {
    name: 'alien',
    variables: [{ name: 'x', prefabIndex: 1 }]
  })
} catch (e) {
  alienErr = String(e)
}
check('unknown-kind variable fails closed', alienErr.includes('only supports kind 3'), alienErr)

// ⑦ 真机副本：解析 probe 的客户端控件ID 变量；原地写同值必须逐字节相等
if (!fs.existsSync(FIXTURE)) {
  console.log('SKIP: real map fixture not found:', FIXTURE)
} else {
  const raw = new Uint8Array(fs.readFileSync(FIXTURE))
  const payload = raw.slice(20, raw.length - 4)
  const entries = parseScriptRegistry(payload)
  const probe = entries.find((entry) => entry.name === 'probe')
  check('fixture probe entry present', probe !== undefined, `entries=${entries.length}`)
  check(
    'fixture probe_text variable = 1073742504',
    probe?.variables.length === 1 &&
      probe.variables[0]!.name === 'probe_text' &&
      probe.variables[0]!.kind === 3 &&
      probe.variables[0]!.prefabIndex === 1073742504
  )
  const same = setScriptVariablesInPayload(payload, {
    name: 'probe',
    variables: [{ name: 'probe_text', prefabIndex: 1073742504 }]
  })
  check(
    'write-same-value roundtrip is byte-identical',
    toHex(same.payload) === toHex(payload),
    `bytes=${same.payload.length}`
  )
  const moved = setScriptVariablesInPayload(payload, {
    name: 'probe',
    variables: [{ name: 'probe_text', prefabIndex: 1073742599 }]
  })
  const movedProbe = parseScriptRegistry(moved.payload).find((entry) => entry.name === 'probe')
  check(
    'fixture set new prefabIndex roundtrip',
    movedProbe?.variables[0]?.prefabIndex === 1073742599
  )
}

console.log(failed === 0 ? 'ALL PASS' : `${failed} FAILED`)
process.exit(failed === 0 ? 0 : 1)
