import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 俄罗斯方块「多人大厅」服务端节点图（地图 hl 1073741834）——2026-12-07 新增
//
// nodeGraphId = 1073741827 == 真实地图里的 _GSTS_lobby（服务端图 type 20000，挂关卡实体 1094713345）。
//   2026-12-07 已创建 / 挂载 / 注入真实存档：回读 433 节点 / 16 变量；同日 19:54 真机试玩日志里
//   出现 lobby-boot + 65 次 lobby-tick（**服务端图 print 在 .gia f22**，f23 是客户端 Lua）。
//   备份在 Save_Level/.gsts/backups/。**重新注入是写 .gil 的破坏性操作，先经用户确认**；
//   落地记录与命令见 workspace/tetris/docs/multiplayer-server-graph.md §4/§6。
// 想不碰真实存档地试跑：用沙箱地图副本（从真实存档拷一份）
//     GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/lobby-graph/BeyondLocal \
//       node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts
// 日常只做编译 + 结构核验（不注入）：
//   node dist/src/cli/gsts.js --config examples/tetris-lobby/gsts.config.ts --noinject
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
