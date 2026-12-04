// .scratch/qax-global-vars/dump-template-evidence.ts — 只读：dump 玩家/角色模板定义与实例的 wire 字段证据。
// 用法: node_modules/.bin/tsx .scratch/qax-global-vars/dump-template-evidence.ts <map.gil> [output.json]
import fs from 'node:fs'

import { readGilPayloadFields } from '../../../src/cli/gil_extract_utils.js'
import { decodeUtf8, parseMessage, type WireField } from '../../../src/injector/binary.js'
import { fieldsOf } from '../../../src/cli/gil_custom_variables.js'

const gilPath = process.argv[2]
const outPath = process.argv[3]
if (!gilPath) throw new Error('Usage: dump-template-evidence.ts <map.gil> [output.json]')

const { payload, fields } = readGilPayloadFields(gilPath)

function vf(buf: Uint8Array, n: number): number | undefined {
  const f = fieldsOf(buf).find((x) => x.field === n && x.wire === 0)
  return f?.value
}

function textOf(buf: Uint8Array): string | undefined {
  try {
    const s = decodeUtf8(buf)
    if (s && s.length > 0 && !/[\u0000-\u0008\u000e-\u001f\ufffd]/.test(s)) return s
  } catch {
    // ignore
  }
  return undefined
}

/** field summary from fieldsOf (offsets relative to slice) */
function summarize(buf: Uint8Array, base: number, maxDepth = 2): any[] {
  const parsed = fieldsOf(buf)
  const out: any[] = []
  for (const f of parsed) {
    const data = f.wire === 2 ? buf.subarray(f.dataStart, f.dataEnd) : undefined
    const item: any = {
      field: f.field,
      wire: f.wire,
      offsetGlobal: base + f.dataStart,
      size: data?.length
    }
    if (f.wire === 0) item.varint = f.value
    else if (f.wire === 2 && data) {
      const t = textOf(data)
      if (t !== undefined) item.text = t
      else if (maxDepth > 0 && data.length > 0) {
        const nested = summarize(data, base + f.dataStart, maxDepth - 1)
        if (nested.length > 0) item.nested = nested
      }
    }
    out.push(item)
  }
  return out
}

const roots = fields
  .filter((f) => f.depth === 1)
  .map((f) => ({ field: f.field, wire: f.wire, byteLength: f.dataEnd - f.dataStart, payloadOffset: f.dataStart }))

const owners = fields.filter((f) => f.depth === 2 && f.p0 === 4 && f.p1 === 1)
const root4 = owners.map((owner, index) => {
  const ob = payload.subarray(owner.dataStart, owner.dataEnd)
  return {
    path: '4.1[' + index + ']',
    payloadOffset: owner.dataStart,
    byteLength: owner.dataEnd - owner.dataStart,
    prefabId: vf(ob, 1),
    basePrefabId: vf(ob, 2),
    fields: summarize(ob, owner.dataStart, 2)
  }
})

const entities = fields.filter((f) => f.depth === 2 && f.p0 === 5 && f.p1 === 1)
const root5All = entities.map((ent, index) => {
  const eb = payload.subarray(ent.dataStart, ent.dataEnd)
  const entFields = fieldsOf(eb)
  const defRefField = entFields.find((f) => f.field === 2 && f.wire === 2)
  return {
    path: '5.1[' + index + ']',
    payloadOffset: ent.dataStart,
    byteLength: ent.dataEnd - ent.dataStart,
    id: vf(eb, 1),
    defRef: defRefField ? vf(eb.subarray(defRefField.dataStart, defRefField.dataEnd), 1) : undefined
  }
})
// 全量 dump 只保留代表性记录：玩家模板主实例 1086324737、一个分页实例 1086324738、角色实例 1090519041、关卡实体。
const DETAIL_IDS = new Set([1086324737, 1086324738, 1090519041, 1094713345])
const root5 = root5All
  .filter((entry) => entry.id !== undefined && DETAIL_IDS.has(entry.id))
  .map((entry) => {
    const ent = entities.find((candidate) => {
      const eb = payload.subarray(candidate.dataStart, candidate.dataEnd)
      return vf(eb, 1) === entry.id
    })!
    const eb = payload.subarray(ent.dataStart, ent.dataEnd)
    return { ...entry, fields: summarize(eb, ent.dataStart, 2) }
  })

function varContainerPaths(start: number, end: number) {
  return fields
    .filter((f) => f.dataStart >= start && f.dataEnd <= end)
    .filter((f) => {
      const p = [f.p0, f.p1, f.p2, f.p3].slice(0, f.depth)
      return p.join('.') === '4.1.8.11' || p.join('.') === '5.1.7.11'
    })
    .map((f) => ({
      path: [f.p0, f.p1, f.p2, f.p3].slice(0, f.depth).join('.'),
      field: f.field,
      byteLength: f.dataEnd - f.dataStart,
      payloadOffset: f.dataStart
    }))
}

const playerDefIndex = root4.findIndex((r) => r.prefabId === 1086324737)
const charDefIndex = root4.findIndex((r) => r.prefabId === 1090519041)

const result = {
  gilPath,
  fileBytes: fs.statSync(gilPath).size,
  payloadBytes: payload.length,
  topLevelRoots: roots,
  root4,
  root5AllIds: root5All,
  root5Details: root5,
  playerDefContainer: playerDefIndex >= 0
    ? varContainerPaths(owners[playerDefIndex].dataStart, owners[playerDefIndex].dataEnd)
    : [],
  characterDefContainer: charDefIndex >= 0
    ? varContainerPaths(owners[charDefIndex].dataStart, owners[charDefIndex].dataEnd)
    : [],
  playerInstanceContainers: root5All
    .filter((e) => e.id === 1086324737 || e.defRef === 1086324737)
    .map((e) => {
      const idx = entities.findIndex((ent) => {
        const eb = payload.subarray(ent.dataStart, ent.dataEnd)
        const ef = fieldsOf(eb)
        const d = ef.find((f) => f.field === 2 && f.wire === 2)
        const defRef = d ? vf(eb.subarray(d.dataStart, d.dataEnd), 1) : undefined
        return vf(eb, 1) === e.id && defRef === e.defRef
      })
      return { id: e.id, defRef: e.defRef, containers: idx >= 0 ? varContainerPaths(entities[idx].dataStart, entities[idx].dataEnd) : [] }
    }),
  characterInstanceContainers: root5All
    .filter((e) => e.id === 1090519041 || e.defRef === 1090519041)
    .map((e) => {
      const idx = entities.findIndex((ent) => {
        const eb = payload.subarray(ent.dataStart, ent.dataEnd)
        const ef = fieldsOf(eb)
        const d = ef.find((f) => f.field === 2 && f.wire === 2)
        const defRef = d ? vf(eb.subarray(d.dataStart, d.dataEnd), 1) : undefined
        return vf(eb, 1) === e.id && defRef === e.defRef
      })
      return { id: e.id, defRef: e.defRef, containers: idx >= 0 ? varContainerPaths(entities[idx].dataStart, entities[idx].dataEnd) : [] }
    })
}

const json = JSON.stringify(result, null, 2)
if (outPath) fs.writeFileSync(outPath, json + '\n')
console.log(json)
