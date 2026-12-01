import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 预部署验证专用（**只读**原版地图 1073741834，禁止注入）。
// 存在的理由：1845 在注册 4 条新信号之前编译不了本图；而 1834 的注册表与原版图完全一致，
// 所以「--noinject 编译 + IR 断言（124 节点 / queries=4 / toasts=4 …）」可以在这里先闭环。
// 产物写 dist-1834/，与生产 dist/ 分开，避免把验证产物误当部署产物。
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: './dist-1834',
  inject: {
    gameRegion: 'China',
    playerId: 110170759,
    mapId: 1073741834,
    nodeGraphId: 1073741825
  }
}

export default config
