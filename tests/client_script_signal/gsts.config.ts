import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 专用 fixture 的独立配置：只编译 tests/client_script_signal/src，
// 产物落到仓库根的 .scratch（不写 dist、不碰其它测试目录）。
// `inject` 只用于**读**目标地图的信号注册表（有 inject 才会有 registry），
// 运行时一律带 `--noinject`，不会写地图。
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: '../../.scratch/client-script-signal/dist',
  inject: {
    gameRegion: 'China',
    playerId: 110170759,
    mapId: 1073741834
  }
}

export default config
