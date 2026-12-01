// frameworks/qxqy-ui/tooling/test-fixtures/tetris-rebuild.config.mjs
// 自测夹具：把参考实现 E:/h/tetris-win11 的构建参数**原样声明**出来，供 build.mjs 在冻结 clone 上做回归。
// 内容与 E:/h/tetris-win11/qxqy/build.mjs 等价（客户端模板清单/服务端预置 textbox/guid 占位符）。
// 说明：这是**测试夹具**，不是 starter 内容（S3 才填 templates/2d-ui 的真实骨架）。
export default {
  projectName: 'tetris',
  main: 'lua/main.lua',
  moduleDirs: ['lua/tetris'],
  output: {
    save: 'tetris.save.json',
    gia: 'device-package/tetris-整合包.gia',
    metaName: '俄罗斯方块',
  },
  // 顺序 = 参考实现 patch 顺序 = guid 分配顺序（cell 必须是 1073742105，参考实现有强校验）
  templates: [
    { kind: 'image', name: 'cell' },
    { kind: 'cursor', name: 'hit' },
    { op: 'remove', id: 'n1' },   // 默认模板面板，删掉只留 cell/hit
    { kind: 'container', name: 'settle', children: [
      { kind: 'textbox', name: 'settleTitle', props: { posX: 0, posY: 150, width: 760, height: 80, fontSize: 44,
        text: '游戏结束', fontColor: '#FFFF4D4D', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' } },
      { kind: 'textbox', name: 'settleScore', props: { posX: 0, posY: 78, width: 760, height: 52, fontSize: 30,
        text: '本局 0 分', fontColor: '#FFFFC24C', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' } },
      { kind: 'textbox', name: 'settleBest', props: { posX: 0, posY: 26, width: 760, height: 44, fontSize: 24,
        text: '最高 0', fontColor: '#FFE8ECF4', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' } },
      { kind: 'textbox', name: 'settleInfo', props: { posX: 0, posY: -22, width: 760, height: 40, fontSize: 22,
        text: '', fontColor: '#B3D6E8F6', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' } },
      { kind: 'textbox', name: 'settleExtra', props: { posX: 0, posY: -62, width: 760, height: 40, fontSize: 22,
        text: '', fontColor: '#B3D6E8F6', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' } },
      { kind: 'textbox', name: 'settleOpts', props: { posX: 0, posY: -112, width: 760, height: 48, fontSize: 28,
        text: '[R] 再来一局　　[Q] 结算明细', fontColor: '#FFE8ECF4', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' } },
    ] },
    { kind: 'textbox', name: 'stext', props: { posX: 0, posY: 0, width: 760, height: 48, fontSize: 24, text: '',
      fontColor: '#FFE8ECF4', horizontalAlignment: 'Middle', verticalAlignment: 'Middle' } },
  ],
  expectGuids: { cell: 1073742105, hit: 1073742106, settle: 1073742107, stext: 1073742114 },
  // 参考实现 v7（重建版）不再预置服务端 textbox：所有文字都是运行时 stext 实例，
  // 预置 textbox 会盖在运行时实例之上（win11 build.mjs 第 3 节结论）。
  server: { hostId: 'n1', removeIds: ['n2', 'n3', 'n4', 'n5', 'n6', 'n7', 'n8', 'n9', 'n10', 'n11'], textboxes: [] },
  guidPlaceholders: {
    '__GUID_CELL__': 'cell',
    '__GUID_HIT__': 'hit',
    '__GUID_SETTLE__': 'settle',
    '__GUID_STEXT__': 'stext',
  },
  script: { mainName: 'tetris', modulePrefix: 'tetris_' },
}
