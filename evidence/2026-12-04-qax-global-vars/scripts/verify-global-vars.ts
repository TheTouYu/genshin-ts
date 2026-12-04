// .scratch/qax-global-vars/verify-global-vars.ts — 只读回读：玩家/角色模板定义 + 全部模板实例容器里的自定义变量。
// 用法: node_modules/.bin/tsx .scratch/qax-global-vars/verify-global-vars.ts <map.gil> <playerPrefabId> <characterPrefabId>
import { createHash } from 'node:crypto'
import fs from 'node:fs'

import { readGilPayloadFields } from '../../../src/cli/gil_extract_utils.js'
import { fieldsOf } from '../../../src/cli/gil_custom_variables.js'
import {
  decodeCustomVariableValue,
  readCharacterInitialCustomVariables,
  readEntityCustomVariables,
  readPlayerInitialCustomVariables
} from '../../../src/cli/gil_custom_variables.js'

const [gilPathRaw, playerRaw, charRaw] = process.argv.slice(2)
if (!gilPathRaw || !playerRaw || !charRaw) {
  throw new Error('Usage: verify-global-vars.ts <map.gil> <playerPrefabId> <characterPrefabId>')
}
const gilPath = gilPathRaw
const playerPrefabId = Number(playerRaw)
const characterPrefabId = Number(charRaw)

const bytes = fs.readFileSync(gilPath)
const sha256 = createHash('sha256').update(bytes).digest('hex')

const { payload, fields } = readGilPayloadFields(gilPath)

function decodeDefinition(definition: { name: string; type: string; typeCode: number; initialValueWire: Uint8Array }) {
  return {
    name: definition.name,
    type: definition.type,
    typeCode: definition.typeCode,
    value: decodeCustomVariableValue(definition as any),
    initialValueWireHex: Buffer.from(definition.initialValueWire).toString('hex')
  }
}

function instanceIdsReferencing(prefabId: number): number[] {
  const ids: number[] = []
  for (const ent of fields.filter((f) => f.depth === 2 && f.p0 === 5 && f.p1 === 1)) {
    const eb = payload.subarray(ent.dataStart, ent.dataEnd)
    const ef = fieldsOf(eb)
    const idField = ef.find((f) => f.field === 1 && f.wire === 0)
    const id = idField?.value
    if (typeof id !== 'number') continue
    const defRefField = ef.find((f) => f.field === 2 && f.wire === 2)
    const defRef = defRefField
      ? fieldsOf(eb.subarray(defRefField.dataStart, defRefField.dataEnd)).find((f) => f.field === 1 && f.wire === 0)?.value
      : undefined
    if (id === prefabId || defRef === prefabId) ids.push(id)
  }
  return ids
}

const playerDef = readPlayerInitialCustomVariables({ gilPath, playerPrefabId })
const characterDef = readCharacterInitialCustomVariables({ gilPath, characterPrefabId })

const playerInstances = instanceIdsReferencing(playerPrefabId).map((id) => {
  let variables: any[] = []
  try {
    variables = readEntityCustomVariables({ gilPath, entityId: id }).variables.map(decodeDefinition)
  } catch (error) {
    variables = [{ error: String((error as Error)?.message ?? error) }]
  }
  return { id, variables }
})
const characterInstances = instanceIdsReferencing(characterPrefabId).map((id) => {
  let variables: any[] = []
  try {
    variables = readEntityCustomVariables({ gilPath, entityId: id }).variables.map(decodeDefinition)
  } catch (error) {
    variables = [{ error: String((error as Error)?.message ?? error) }]
  }
  return { id, variables }
})

console.log(
  JSON.stringify(
    {
      gilPath,
      fileBytes: bytes.length,
      sha256,
      playerPrefabId,
      playerDef: playerDef.variables.map(decodeDefinition),
      playerInstanceCount: playerInstances.length,
      playerInstances,
      characterPrefabId,
      characterDef: characterDef.variables.map(decodeDefinition),
      characterInstanceCount: characterInstances.length,
      characterInstances
    },
    null,
    2
  )
)
