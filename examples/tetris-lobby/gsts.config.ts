import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 俄罗斯方块「多人大厅」服务端节点图（地图 hl 1073741834）——2026-12-07 新增
//
// ⚠ nodeGraphId = 1073741827 是**沙箱地图副本**里创建的 _GSTS_lobby（服务端图，type 20000，
//   挂在关卡实体 1094713345 上，2026-12-07 沙箱实测）。真实存档里**还没有这张图**：
//   创建/挂载/注入都是写 .gil 的破坏性操作，必须先经用户确认，命令见
//   workspace/tetris/docs/multiplayer-server-graph.md §4。
//   沙箱里跑完整注入（不碰真实存档）：
//     GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/lobby-graph/BeyondLocal \
//       node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
// 本文件在 --noinject 下只做编译 + 结构核验；注入/挂载都不在本轮范围。
// 编译验证用的是**沙箱地图副本**（不碰真实存档）：
//   GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/lobby-graph/BeyondLocal node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: './dist',
  inject: {
    gameRegion: 'China',
    playerId: 110170759,
    mapId: 1073741834,
    nodeGraphId: 1073741827
  },
  // 玩家实体上的 4 个 int 自定义变量（graph.ts 里按名字 setCustomVariable）。
  // 玩家模板 1086324737：tetris_seat 就声明在它上面（v6.42 真机验证过的一条路），
  // 所以这里沿用同一个模板；syncInstances 缺省 true（player/character 会同步场景实例容器）。
  // 应用命令（只写沙箱副本，不碰真实存档）：
  //   node dist/src/cli/gsts.js assets:custom-variables --config examples/tetris-lobby/gsts.config.ts \
  //     --gil <沙箱副本.gil> --write
  assets: {
    customVariables: [
      {
        target: 'player',
        prefabId: 1086324737,
        declarations: [
          { name: 'tetris_lobby_state', type: 'int' },
          { name: 'tetris_lobby_seats', type: 'int' },
          { name: 'tetris_lobby_seats_hi', type: 'int' },
          { name: 'tetris_lobby_me', type: 'int' }
        ]
      }
    ]
  }
}

export default config
