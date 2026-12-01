import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 生产目标：重建地图 1073741845（_GSTS_game / 1073741825，挂关卡实体 1094713345）。
//
// ⚠ 部署顺序闸门：本图引用 4 条信号（tetris_settle[seat] / tetris_ach[id,delta,seat] /
//   tetris_ach_toast[id] / tetris_seat[seat]）。1845 目前只注册了旧版
//   tetris_settle[seat:int, data:int_list]，所以**直接拿这份 config 编译会报**
//   "signal is not registered in target map" —— 这是预期行为，不是 bug。
//   正确顺序：① 按 SERVER-CHAIN.md 先把 4 条信号 + 成就表写进 1845（需 Lead 批准）
//            ② 再 `--noinject` 预演一遍（此时信号注册齐全）
//            ③ 最后去掉 --noinject 注入。
//   写 1845 之前的图逻辑验证走 gsts.oracle-1834.ts（只读原版地图，4 条信号已注册）。
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: './dist',
  inject: {
    gameRegion: 'China',
    playerId: 110170759,
    mapId: 1073741845,
    nodeGraphId: 1073741825
  }
}

export default config
