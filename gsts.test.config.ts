import type { GstsConfig } from './src/compiler/gsts_config.js'

const config: GstsConfig = {
  compileRoot: '.',
  entries: [
    './tests',
    '!./tests/manual/**/*.ts',
    '!./tests/composite/**/*.ts',
    '!./tests/image-editor/**/*.ts',
    '!./tests/generated/other.*.ts',
    '!./tests/generated/*.literal.ts',
    '!./tests/generated/*.wire.ts',
    '!./tests/generated/classic.events.ts',
    '!./tests/generated/events.ts',
    '!./tests/layout/physics-motion/**/*.ts',
    // 独立 fixture：自带 gsts.config.ts，靠目标地图的信号注册表编译（见 tests/client_script_signal/）
    '!./tests/client_script_signal/**/*.ts',
    // 独立 fixture：同样靠目标地图（1073741852）的信号注册表编译（见 tests/qax_server_signal/）
    '!./tests/qax_server_signal/**/*.ts',
    // 离线音频样本需要 qax_ping / qax_pong / qax_bgm，使用自己的 qax-offline 沙盒单独运行。
    '!./tests/qax_bgm/**/*.ts',
    '!./tests/builtins_math_success_test.ts',
    '!./tests/local_variable_list_literal_test.ts',
    '!./tests/local_variable_d2_api_test.ts',
    '!./tests/data_type_conversion_invalid_test.ts',
    '!./tests/signal_parameters_test.ts',
    '!./tests/generate-signal-min-send-monitor.ts',
    '!./tests/composite_bool_parameter_reference_repro.ts',
    '!./tests/manual_verify_post_v0_1_9_nodes.ts',
    '!./tests/manual_verify_2026_07_enum_updates.ts',
    '!./tests/layout-r6-b3-data-composite.ts',
    '!./tests/layout-r6-b3-pure-data-repro.ts',
    '!./tests/layout-r6-b4-pure-data-composite.ts',
    '!./tests/layout/layout-physics-motion-step0-init.ts',
    // Intentional invalid examples are exercised by ESLint, not batch compilation.
    '!./tests/eslint_rules_showcase.ts'
  ],
  outDir: './dist',
  inject: {
    gameRegion: 'China',
    playerId: Number(process.env.GSTS_TEST_PLAYER_ID ?? 110170759),
    // 修复：原来写死 1073741848，本机存档里没有这张图会让整条 npm test 在编译步 exit 1、0 条断言执行。
    // 现在可用 GSTS_TEST_MAP_ID 覆盖（CI 必须显式设置，保证不同图的信号注册表不影响结果）。
    mapId: Number(process.env.GSTS_TEST_MAP_ID ?? 1073741848)
  },
  options: {
    optimize: {
      precompileExpression: false,
      removeUnusedNodes: false
    }
  }
}

export default config
