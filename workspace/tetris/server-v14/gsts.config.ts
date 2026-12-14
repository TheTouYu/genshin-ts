import type { GstsConfig } from '../../../src/compiler/gsts_config.js'

// workspace/tetris v14 服务端图（单房单场）：
//   A = src/graph.ts → _GSTS_lobby / 1073741827（替换现役 A）
//   B = src/run.ts   → _GSTS_run   / 1073741826（替换现役 B）
// 两张图都挂同一关卡实体 1094713345；跨图状态桥 = 玩家实体自定义变量
//   tetris_lobby_state/_seats/_seats_hi/_me（A 写、B 读；v14 客户端只读 60-63 快照）。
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
    // 目标图 1073741827/1073741826 都是本工程自己的服务端图，注入后会改名为 _GSTS_lobby/_GSTS_run
    skipSafeCheck: true
  }
}

export default config
