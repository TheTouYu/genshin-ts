// .scratch/qax-global-vars/global-vars.gsts.config.ts
// 仅用于 assets:custom-variables 的候选生成：不参与 gsts 编译/注入。
// target=player / character（GstsCustomVariableOperation.target）声明玩家模板 / 角色模板的初始自定义变量；
// prefabId 由地图 root4.1 实测确认：玩家模板 1086324737（base 1000000），角色模板 1090519041（base 1000001）。
import type { GstsConfig } from '../../../src/compiler/gsts_config.js'

const config: GstsConfig = {
  compileRoot: '.',
  entries: [],
  outDir: './dist',
  assets: {
    customVariables: [
      {
        target: 'player',
        prefabId: 1086324737,
        declarations: [{ name: 'qax_player_var', type: 'int', initialValue: 7n }]
      },
      {
        target: 'character',
        prefabId: 1090519041,
        declarations: [{ name: 'qax_avatar_var', type: 'int', initialValue: 9n }]
      }
    ]
  }
}

export default config
