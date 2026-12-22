import type { GstsConfig } from '../../../src/compiler/gsts_config.js'

// workspace/tetris v14 服务端图（单房单场）：
//   A = src/graph.ts → _GSTS_lobby / 1073741827（替换现役 A）
//   B = src/run.ts   → _GSTS_run   / 1073741826（替换现役 B）
//   C = src/tick.ts  → _GSTS_room_tick / 1073741828（先用 tools/prepare-room.mjs 在副本建图）
// 三张图挂同一关卡实体 1094713345；A/C 写 tr14_*，B 只读 12 个路由字段。
//   保留 tetris_lobby_state/_seats/_seats_hi/_me，客户端用 _me 识别身份，60–63 接收快照。
// 编译（不碰真实存档；GSTS_BEYOND_LOCAL_ROOT 指向地图副本的 BeyondLocal 根）：
//   GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/v14-server/candidate/BeyondLocal \
//     node dist/src/cli/gsts.js --config workspace/tetris/server-v14/gsts.config.ts --noinject
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: './dist',
  inject: {
    gameRegion: 'China',
    playerId: 110170759,
    mapId: 1073741834,
    nodeGraphId: 1073741827,
    extractResources: false,
    // 仅向已有且已核对的三张服务端图写入，禁止对未建图的旧地图直接注入。
    skipSafeCheck: false
  }
}

export default config
