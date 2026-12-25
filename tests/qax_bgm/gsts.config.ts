import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 隔离 fixture：qax_bgm(index) → 修改玩家背景音乐。inject 只用于读目标地图的信号注册表。
// 用法：node bin/gsts.mjs -c tests/qax_bgm/gsts.config.ts --noinject
if (!process.env.GSTS_BEYOND_LOCAL_ROOT?.endsWith('qax-offline')) {
  throw new Error('qax_bgm needs an isolated GSTS_BEYOND_LOCAL_ROOT fixture and --noinject')
}
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: '../../.scratch/qax-bgm/dist',
  inject: {
    gameRegion: 'China',
    playerId: 1,
    mapId: 1073741852
  }
}

export default config
