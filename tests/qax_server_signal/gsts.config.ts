import type { GstsConfig } from '../../src/compiler/gsts_config.js'

// 隔离 fixture：服务端图 → 客户端脚本信号（sendSignalToClientScript → qax_pong）。
//
// 为什么不在 gsts.test.config.ts 主入口里：Stage 3 编码信号节点时必须拿到**目标地图的信号
// 注册表**（inject 配置里的地图 GIL），否则 finalizeSignalEncoding / assertRegisteredSchema
// 会抛「signal is not registered in target map」。本 fixture 自带 config（inject 指向测试床
// 1073741852，只用于**读**注册表），运行时一律 `--noinject`，绝不写地图。
// 主配置里需保留一行排除（与 tests/client_script_signal 同款）：
//   '!./tests/qax_server_signal/**/*.ts'
//
// 用法（仓库根执行）：
//   node bin/gsts.mjs -c tests/qax_server_signal/gsts.config.ts --noinject
// 产物：.scratch/qax-server-signal/dist/tests/qax_server_signal/src/graph.gia（+ .gs.ts / .ir.json）
const config: GstsConfig = {
  compileRoot: './src',
  entries: ['.'],
  outDir: '../../.scratch/qax-server-signal/dist',
  inject: {
    gameRegion: 'China',
    playerId: 110170759,
    mapId: 1073741852
  }
}

export default config
