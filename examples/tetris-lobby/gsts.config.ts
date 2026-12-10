import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 俄罗斯方块「多人」服务端节点图（地图 hl 1073741834）——2026-12-10 拆成两张图（v2.0）
//
// 单图时代（2026-12-07 起）：_GSTS_lobby / 1073741827 一张图全包大厅 + 对局 + 中继，v1.4 涨到
// 1482 根节点 + 5 个内置复合实例 ≈ 3039 节点，编辑器试玩校验报「节点图节点数超标 3039，最大值 3000」。
// 现在按职责拆开、挂同一关卡实体 1094713345：
//   A = src/graph.ts → _GSTS_lobby / 1073741827：开局 VOTE/SEAT/READY + 动作 vote/claim/ready/force/ack。
//   B = src/run.ts   → _GSTS_run   / 1073741826：对局 COUNT/PLAY/RUN/SETTLE + 动作 playready/again/back/leave
//                      + tetris_mp_msg 中继/结算（复用地图里现有空图「新建节点图」1073741826）。
// 跨图事实只走玩家实体自定义变量 tetris_lobby_state/_seats/_seats_hi（客户端本来就在轮询这三个字）。
//   ⚠ 图变量跨图不共享；交接协议见 src/shared/handoff.ts，A/B 的 active 变量控制谁在写。
// entries 里的 '.' 会匹配 src/**/*.ts：src/shared/*.ts 只是被 import 的模块（没有 g.server，
//   产物是 .gs.ts 不是 .json），不会成为第二/第三个入口；入口判定 = 源码里有 g.server(...)。
// 注入：批量模式（多个 IR）**忽略 inject.nodeGraphId，按每个 GIA 自己的 graph id 推断目标图**，
//   所以 A/B 会各自写回 1073741827 / 1073741826。**重新注入是写 .gil 的破坏性操作，先经用户确认**；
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
    // 单文件模式的目标图；批量模式（本配置产出 2 个 IR）按各 GIA 的 graph id 推断，不用这行。
    nodeGraphId: 1073741827,
    // ⚠ 2026-12-10 拆图时实测：B 复用地图里遗留的空图「新建节点图」1073741826，它带 2 个占位节点
    // 且名字不是 _GSTS*，注入安全闸会拒写（"target NodeGraph not empty and name not _GSTS*"）。
    // 本配置的两个目标（1073741827/1073741826）都是本工程自己的大厅图，故关闭该闸；
    // 注入后目标图会被改名为 IR 里的 _GSTS_lobby / _GSTS_run。
    skipSafeCheck: true
  },
  // 玩家实体上的 4 个 int 自定义变量（两张图都按名字 setCustomVariable：
  // A 写 4 个（含 tetris_lobby_me），B 写 3 个状态字；客户端只读 PlayerSelf 这一份容器）。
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
