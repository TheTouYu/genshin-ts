// .scratch/qax-global-vars/scan-global-vars.ts — 只读扫描：玩家模板 / 角色模板 prefab id 与其实例变量容器。
// 用法: cd /e/h/genshin-ts && node_modules/.bin/tsx .scratch/qax-global-vars/scan-global-vars.ts <map.gil>
import { readGilPayloadFields } from '../../../src/cli/gil_extract_utils.js'
import { decodeCustomVariableValue, fieldsOf, parseDefinition } from '../../../src/cli/gil_custom_variables.js'

const gilPath = process.argv[2]
if (!gilPath) throw new Error('Usage: tsx scan-global-vars.ts <map.gil>')

const { payload, fields } = readGilPayloadFields(gilPath)

function vf(buf: Uint8Array, n: number): number | undefined {
  const f = fieldsOf(buf).find((x) => x.field === n && x.wire === 0)
  return f?.value
}

// ---- root4.1 元件/CustomPrefab 定义 ----
const owners = fields.filter((f) => f.depth === 2 && f.p0 === 4 && f.p1 === 1)
const root4: any[] = []
for (const owner of owners) {
  const ob = payload.subarray(owner.dataStart, owner.dataEnd)
  const prefabId = vf(ob, 1)
  const basePrefabId = vf(ob, 2)
  const varFields = fields.filter(
    (f) => f.depth === 5 && f.p0 === 4 && f.p1 === 1 && f.p2 === 8 && f.p3 === 11 && f.p4 === 1 &&
      f.dataStart >= owner.dataStart && f.dataEnd <= owner.dataEnd
  )
  const variables = varFields
    .map((f) => parseDefinition(payload, f))
    .filter((d): d is NonNullable<typeof d> => !!d)
    .map((d) => ({ name: d.name, type: d.type, typeCode: d.typeCode, value: decodeCustomVariableValue(d) }))
  root4.push({ prefabId, basePrefabId, variables })
}

// ---- root5.1 场景实体 ----
const entities = fields.filter((f) => f.depth === 2 && f.p0 === 5 && f.p1 === 1)
const root5: any[] = []
for (const ent of entities) {
  const eb = payload.subarray(ent.dataStart, ent.dataEnd)
  const entFields = fieldsOf(eb)
  const id = vf(eb, 1)
  const defRefField = entFields.find((f) => f.field === 2 && f.wire === 2)
  const defRef = defRefField ? vf(eb.subarray(defRefField.dataStart, defRefField.dataEnd), 1) : undefined
  const varFields = fields.filter(
    (f) => f.depth === 5 && f.p0 === 5 && f.p1 === 1 && f.p2 === 7 && f.p3 === 11 && f.p4 === 1 &&
      f.dataStart >= ent.dataStart && f.dataEnd <= ent.dataEnd
  )
  const variables = varFields
    .map((f) => parseDefinition(payload, f))
    .filter((d): d is NonNullable<typeof d> => !!d)
    .map((d) => ({ name: d.name, type: d.type, typeCode: d.typeCode, value: decodeCustomVariableValue(d) }))
  root5.push({ id, defRef, variables })
}

// ---- 文本线索 ----
const textHits: Array<{ text: string; offset: number }> = []
for (const needle of ['玩家模板', '角色模板', '默认模版', '角色编辑']) {
  const nb = Buffer.from(needle, 'utf8')
  let start = 0
  while (start < payload.length) {
    const at = Buffer.from(payload).indexOf(nb, start)
    if (at < 0) break
    textHits.push({ text: needle, offset: at })
    start = at + nb.length
  }
}

const PLAYER = 1086324737
const CHARACTER = 1090519041
console.log(JSON.stringify({
  gilPath,
  payloadBytes: payload.length,
  root4Count: root4.length,
  root4,
  root5Count: root5.length,
  root5,
  playerTemplate: {
    id: PLAYER,
    def: root4.find((r) => r.prefabId === PLAYER),
    instances: root5.filter((e) => e.id === PLAYER || e.defRef === PLAYER)
  },
  characterTemplate: {
    id: CHARACTER,
    def: root4.find((r) => r.prefabId === CHARACTER),
    instances: root5.filter((e) => e.id === CHARACTER || e.defRef === CHARACTER)
  },
  textHits
}, null, 2))
