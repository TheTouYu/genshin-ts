import assert from 'node:assert/strict'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

import { buildFile } from '../src/injector/binary.js'
import { createMap } from '../src/cli/maps.js'
import { parseWireMessage } from '../src/cli/static_assembly/wire.js'

/**
 * maps:create 落盘形态回归（2026-12-01）。
 *
 * 为什么要有它：CLI 的 dist 曾落后 src 五天没人发现（仓库根目录被别的进程独占，
 * tsc 的 include 枚举不出文件 → TS18003 → 构建静默失败、dist 停在旧版），
 * 旧版 maps:create 写**扁平** `<saveLevelDir>/<id>.gil`；而现役存档与编辑器只认
 * `<saveLevelDir>/<id>/<id>.gil`，扁平图会被游戏当旧档迁移成空壳（内容丢、mounts=0）。
 * 这个用例把「目录形态 + Temp 同 sha + gip 登记 + 骨架 root + 节点图占位」钉成判据，
 * 且在临时目录里跑，不碰真实存档、不进编辑器列表。
 */
const HEADER = { schema: 1, headTag: 0x0326, fileType: 2, tailTag: 0x0679 }

const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'gsts-maps-create-'))
const player = path.join(tmpRoot, '110170759')
const saveLevel = path.join(player, 'Beyond_Local_Save_Level')
fs.mkdirSync(saveLevel, { recursive: true })
fs.mkdirSync(path.join(player, 'Temp'), { recursive: true })

// 空 gip：合法 header + 空 payload，createMap 会往里追加一条地图条目
const gipPath = path.join(player, 'Beyond_Local_Save_Player.gip')
fs.writeFileSync(gipPath, buildFile(new Uint8Array(), HEADER))

try {
  const result = createMap(saveLevel, 'probe-map', { graphs: ['_GSTS_game'], warn: () => {} })

  assert.match(result.gilPath, /[\\/]\d+[\\/]\d+\.gil$/, '必须落目录形态 <id>/<id>.gil')
  assert.equal(fs.existsSync(path.join(saveLevel, `${result.mapId}.gil`)), false, '不得出现扁平 <id>.gil')
  assert.equal(fs.existsSync(result.gilPath), true, '目录内文件必须存在')

  const tempCopy = path.join(player, 'Temp', `${result.mapId}.gil`)
  assert.equal(fs.existsSync(tempCopy), true, '必须同步到 Temp（编辑器只读 Temp）')
  assert.deepEqual(fs.readFileSync(tempCopy), fs.readFileSync(result.gilPath), 'Temp 与 Save 必须同 sha')

  assert.equal(
    fs.readFileSync(gipPath).includes(Buffer.from('probe-map', 'utf8')),
    true,
    'gip 必须登记地图条目（编辑器列表读 gip，不扫目录）'
  )

  const bytes = fs.readFileSync(result.gilPath)
  const roots = (parseWireMessage(bytes.subarray(20, bytes.length - 4)) ?? []).map((f) => f.number)
  assert.deepEqual(roots.sort((a, b) => a - b), [1, 2, 4, 6, 8, 10, 27, 34, 39, 40, 41], '骨架 root 集合')
  assert.equal(bytes.includes(Buffer.from('_GSTS_game', 'utf8')), true, '节点图占位名必须写入')

  console.log(
    `maps:create PASS — mapId=${result.mapId} bytes=${result.size} roots=${roots.length} ` +
      'dir-form/temp-sha/gip/graph 全部符合'
  )
} finally {
  fs.rmSync(tmpRoot, { recursive: true, force: true })
}
