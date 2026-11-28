import type { GstsConfig } from '../../../src/compiler/gsts_config.js'

// 俄罗斯方块「真结算」服务端节点图（地图 hl 1073741834）
//
// ⚠ 地图里这张图的**实际 id 是 1073741825**（2026-10 首次 `assets:node-graphs create` 自动分配；
//   2026-11-29 `parse-gil-node-graph --list` / `assets:mounts list` 实测：`_GSTS_graph`，type 20000，
//   挂在关卡实体 1094713345 上）。源码 graph.ts 里写的 1082130480 只是编写期的 id，注入（replace 模式）
//   会把它替换成目标图 id。这里若写 1082130480，注入会报「target NodeGraph not found」。
//   （1082130433+ 是造物段，别拿去当新图 id。）
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: './dist',
  inject: {
    gameRegion: 'China',
    playerId: 110170759,
    mapId: 1073741834,
    nodeGraphId: 1073741825
  }
}

export default config
