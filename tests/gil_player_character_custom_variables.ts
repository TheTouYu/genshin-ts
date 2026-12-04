// tests/gil_player_character_custom_variables.ts — 玩家模板 / 角色模板初始自定义变量的离线回归。
// 覆盖：模板定义追加（4.1.8.11）→ 模板实例容器同步（5.1.7.11）→ 定义与全部实例回读 → 二次运行幂等 → 源文件不变。
// 输入可以是「未声明」的原始地图，也可以是已声明过的候选 GIL（幂等输入会跳过首次计数断言）。
// 用法: node_modules/.bin/tsx tests/gil_player_character_custom_variables.ts <map.gil> <player-prefab-id> <character-prefab-id> [expected-player-instances] [expected-character-instances]
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { copyFileSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

import { readGilPayloadFields } from '../src/cli/gil_extract_utils.js'
import { fieldsOf } from '../src/cli/gil_custom_variables.js'
import {
  applyCustomPrefabInitialCustomVariableDeclarations,
  decodeCustomVariableValue,
  readCharacterInitialCustomVariables,
  readEntityCustomVariables,
  readPlayerInitialCustomVariables,
  syncCharacterCustomVariableDeclarations,
  syncPlayerCustomVariableDeclarations
} from '../src/cli/gil_custom_variables.js'

const [
  sourceGilPath,
  playerIdRaw,
  characterIdRaw,
  expectedPlayerInstancesRaw,
  expectedCharacterInstancesRaw
] = process.argv.slice(2)

const playerPrefabId = Number(playerIdRaw)
const characterPrefabId = Number(characterIdRaw)
if (
  !sourceGilPath ||
  !Number.isSafeInteger(playerPrefabId) ||
  !Number.isSafeInteger(characterPrefabId)
) {
  throw new Error(
    'Usage: tsx tests/gil_player_character_custom_variables.ts <map.gil> <player-prefab-id> <character-prefab-id> [expected-player-instances] [expected-character-instances]'
  )
}
const expectedPlayerInstances =
  expectedPlayerInstancesRaw === undefined ? undefined : Number(expectedPlayerInstancesRaw)
const expectedCharacterInstances =
  expectedCharacterInstancesRaw === undefined ? undefined : Number(expectedCharacterInstancesRaw)

const sha256Of = (filePath: string) =>
  createHash('sha256').update(readFileSync(filePath)).digest('hex')

const sourceShaBefore = sha256Of(sourceGilPath)
const sourceBytesBefore = readFileSync(sourceGilPath)

const tempDir = mkdtempSync(join(tmpdir(), 'gsts-gil-player-character-variables-'))
const gilPath = join(tempDir, 'player-character.gil')
copyFileSync(sourceGilPath, gilPath)

function instanceIdsReferencing(mapPath: string, prefabId: number): number[] {
  const { payload, fields } = readGilPayloadFields(mapPath)
  const ids: number[] = []
  for (const ent of fields.filter((field) => field.depth === 2 && field.p0 === 5 && field.p1 === 1)) {
    const entityBytes = payload.subarray(ent.dataStart, ent.dataEnd)
    const entityFields = fieldsOf(entityBytes)
    const id = entityFields.find((field) => field.field === 1 && field.wire === 0)?.value
    if (typeof id !== 'number') continue
    const defRefField = entityFields.find((field) => field.field === 2 && field.wire === 2)
    const defRef = defRefField
      ? fieldsOf(entityBytes.subarray(defRefField.dataStart, defRefField.dataEnd)).find(
          (field) => field.field === 1 && field.wire === 0
        )?.value
      : undefined
    if (id === prefabId || defRef === prefabId) ids.push(id)
  }
  return ids
}

function valueOf(variables: ReturnType<typeof readEntityCustomVariables>['variables'], name: string) {
  const definition = variables.find((entry) => entry.name === name)
  return definition ? decodeCustomVariableValue(definition) : undefined
}

function existingValue(mapPath: string, entityId: number, name: string, templatePrefabId: number) {
  // 模板定义（4.1.8.11）与场景实例（5.1.7.11）分开读；这里统一用 entity id 读场景实例。
  if (entityId === templatePrefabId) {
    // 场景实例 id 可能等于模板 id（玩家/角色模板特有形态），优先按实例读，读不到再按模板读。
    try {
      return valueOf(readEntityCustomVariables({ gilPath: mapPath, entityId }).variables, name)
    } catch {
      return undefined
    }
  }
  try {
    return valueOf(readEntityCustomVariables({ gilPath: mapPath, entityId }).variables, name)
  } catch {
    return undefined
  }
}

const playerDeclarations = [
  { name: 'qax_player_var', type: 'int' as const, initialValue: 7n }
]
const characterDeclarations = [
  { name: 'qax_avatar_var', type: 'int' as const, initialValue: 9n }
]

// ---- 输入现状：原始地图 = 未声明；候选/已写地图 = 已声明（第二次运行时幂等） ----
const initialPlayerDef = readPlayerInitialCustomVariables({ gilPath, playerPrefabId })
const initialCharacterDef = readCharacterInitialCustomVariables({ gilPath, characterPrefabId })
const alreadyDeclaredPlayer = valueOf(initialPlayerDef.variables, 'qax_player_var') === 7
const alreadyDeclaredCharacter = valueOf(initialCharacterDef.variables, 'qax_avatar_var') === 9
const initialPlayerInstanceIds = instanceIdsReferencing(gilPath, playerPrefabId)
const initialCharacterInstanceIds = instanceIdsReferencing(gilPath, characterPrefabId)
const playerInstancesAlreadyDeclared = initialPlayerInstanceIds.every(
  (entityId) => existingValue(gilPath, entityId, 'qax_player_var', playerPrefabId) === 7
)
const characterInstancesAlreadyDeclared = initialCharacterInstanceIds.every(
  (entityId) => existingValue(gilPath, entityId, 'qax_avatar_var', characterPrefabId) === 9
)

// ---- 第一遍：写模板定义 + 同步模板实例 ----
writeFileSync(
  gilPath,
  applyCustomPrefabInitialCustomVariableDeclarations({
    gilPath,
    prefabId: playerPrefabId,
    declarations: playerDeclarations
  }).bytes
)
const playerSync = syncPlayerCustomVariableDeclarations({
  gilPath,
  playerPrefabId,
  declarations: playerDeclarations
})
writeFileSync(gilPath, playerSync.bytes)
if (alreadyDeclaredPlayer && playerInstancesAlreadyDeclared) {
  assert.equal(playerSync.synchronizedInstanceCount, 0, 'pre-declared player variable must not sync again')
} else {
  assert.ok(
    playerSync.synchronizedInstanceCount >= 1,
    'player template instances must be synchronized'
  )
  if (expectedPlayerInstances !== undefined && !alreadyDeclaredPlayer) {
    assert.equal(playerSync.synchronizedInstanceCount, expectedPlayerInstances)
  }
}

writeFileSync(
  gilPath,
  applyCustomPrefabInitialCustomVariableDeclarations({
    gilPath,
    prefabId: characterPrefabId,
    declarations: characterDeclarations
  }).bytes
)
const characterSync = syncCharacterCustomVariableDeclarations({
  gilPath,
  characterPrefabId,
  declarations: characterDeclarations
})
writeFileSync(gilPath, characterSync.bytes)
if (alreadyDeclaredCharacter && characterInstancesAlreadyDeclared) {
  assert.equal(characterSync.synchronizedInstanceCount, 0, 'pre-declared character variable must not sync again')
} else {
  assert.ok(
    characterSync.synchronizedInstanceCount >= 1,
    'character template instances must be synchronized'
  )
  if (expectedCharacterInstances !== undefined && !alreadyDeclaredCharacter) {
    assert.equal(characterSync.synchronizedInstanceCount, expectedCharacterInstances)
  }
}

// ---- 回读模板定义 ----
const playerDef = readPlayerInitialCustomVariables({ gilPath, playerPrefabId })
assert.equal(valueOf(playerDef.variables, 'qax_player_var'), 7)
const characterDef = readCharacterInitialCustomVariables({ gilPath, characterPrefabId })
assert.equal(valueOf(characterDef.variables, 'qax_avatar_var'), 9)

// ---- 回读全部模板实例容器 ----
const playerInstanceIds = instanceIdsReferencing(gilPath, playerPrefabId)
const characterInstanceIds = instanceIdsReferencing(gilPath, characterPrefabId)
assert.ok(playerInstanceIds.length >= 1)
assert.ok(characterInstanceIds.length >= 1)
if (expectedPlayerInstances !== undefined) assert.equal(playerInstanceIds.length, expectedPlayerInstances)
if (expectedCharacterInstances !== undefined) assert.equal(characterInstanceIds.length, expectedCharacterInstances)
for (const entityId of playerInstanceIds) {
  const instance = readEntityCustomVariables({ gilPath, entityId })
  assert.equal(valueOf(instance.variables, 'qax_player_var'), 7, 'player instance ' + entityId)
}
for (const entityId of characterInstanceIds) {
  const instance = readEntityCustomVariables({ gilPath, entityId })
  assert.equal(valueOf(instance.variables, 'qax_avatar_var'), 9, 'character instance ' + entityId)
}

// ---- 第二遍：幂等（不再产生变更，文件逐字节不变） ----
const shaAfterFirstPass = sha256Of(gilPath)
const secondPlayerApply = applyCustomPrefabInitialCustomVariableDeclarations({
  gilPath,
  prefabId: playerPrefabId,
  declarations: playerDeclarations
})
assert.deepEqual(secondPlayerApply.changed, [])
writeFileSync(gilPath, secondPlayerApply.bytes)
const secondPlayerSync = syncPlayerCustomVariableDeclarations({
  gilPath,
  playerPrefabId,
  declarations: playerDeclarations
})
assert.equal(secondPlayerSync.synchronizedInstanceCount, 0)
writeFileSync(gilPath, secondPlayerSync.bytes)
const secondCharacterApply = applyCustomPrefabInitialCustomVariableDeclarations({
  gilPath,
  prefabId: characterPrefabId,
  declarations: characterDeclarations
})
assert.deepEqual(secondCharacterApply.changed, [])
writeFileSync(gilPath, secondCharacterApply.bytes)
const secondCharacterSync = syncCharacterCustomVariableDeclarations({
  gilPath,
  characterPrefabId,
  declarations: characterDeclarations
})
assert.equal(secondCharacterSync.synchronizedInstanceCount, 0)
writeFileSync(gilPath, secondCharacterSync.bytes)
assert.equal(sha256Of(gilPath), shaAfterFirstPass, 'second pass must be byte-identical')

// ---- 源文件保持不变 ----
assert.equal(sha256Of(sourceGilPath), sourceShaBefore)
assert.equal(readFileSync(sourceGilPath).equals(sourceBytesBefore), true)

console.log(
  JSON.stringify(
    {
      sourceGilPath,
      sourceSha256: sourceShaBefore,
      playerPrefabId,
      characterPrefabId,
      alreadyDeclaredInSource: {
        playerDef: alreadyDeclaredPlayer,
        playerInstances: playerInstancesAlreadyDeclared,
        characterDef: alreadyDeclaredCharacter,
        characterInstances: characterInstancesAlreadyDeclared
      },
      playerSynchronizedInstances: playerSync.synchronizedInstanceCount,
      characterSynchronizedInstances: characterSync.synchronizedInstanceCount,
      playerInstanceIds,
      characterInstanceIds,
      playerVar: valueOf(playerDef.variables, 'qax_player_var'),
      characterVar: valueOf(characterDef.variables, 'qax_avatar_var'),
      idempotent: true,
      sourceUnmodified: true
    },
    null,
    2
  )
)
