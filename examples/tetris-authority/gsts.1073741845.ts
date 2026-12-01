import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// per-map 配置（部署脚本按 gsts.<mapId>.ts 命名约定找它；内容与 gsts.config.ts 相同）。
// mapId 1073741845 = 重建版试玩地图；nodeGraphId 1073741825 = 地图内已挂载的 _GSTS_game。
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
