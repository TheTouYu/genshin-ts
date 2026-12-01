# frameworks/qxqy-ui/tooling —— 可移植的 2D UI 游戏工具链

从参考实现（workspace/tetris 原版 + E:/h/tetris-win11 重建版）的 qxqy/ 移植并**参数化**：不再写死 tetris、
不再 import /home/h 或 file:///H:/ 绝对路径、不再用 Windows 恒 false 的主块守卫。

## 文件

| 文件 | 作用 |
|---|---|
| paths.mjs | **路径唯一入口**：模拟器根 / genshin-ts 仓库根 / 游戏工程根 / LocalLow+uid / mapGil+SaveLevel+Temp；simUrl()、isMain()、commonOptions() |
| buildtag.mjs | 版本戳（BUILD_TAG）与模块指纹（MODULE_FP/MODULE_N）的唯一来源 |
| build.mjs | 模拟器 studio 组装工程 → <工程>.save.json + device-package/<工程>-整合包.gia，并做成功后验 |
| runner.mjs | 离线跑 tests/*.json 用例（playRunCase + 音效断言 + Lua 错误尾部） |
| shots.mjs | 出图 + frame.json 帧快照 + 文本 fits 审计（有红即退出非零） |
| test-fixtures/tetris-rebuild.config.mjs | 自测夹具：参考实现重建版的构建参数（不是 starter 内容） |

## 用法

    # 构建（配置见下；缺省最小配置 = 一个 cell 模板 + 服务端 n1 当脚本宿主）
    node frameworks/qxqy-ui/tooling/build.mjs --project /path/to/game --config qxqy/build.config.mjs

    # 跑用例（缺省存档：工程根下唯一的 *.save.json；缺省用例目录：<工程>/tests）
    node frameworks/qxqy-ui/tooling/runner.mjs --project /path/to/game [--save x.save.json] [--canvas mobile-16-9] [文件名过滤...]

    # 出图（缺省 1 屏 title；显式 --out 按 cwd 解析，缺省落 <工程>/docs/shots/latest）
    node frameworks/qxqy-ui/tooling/shots.mjs --project /path/to/game --out docs/shots/latest --screen title

    # 自测夹具在冻结 clone 上跑（S2 验收命令）
    node frameworks/qxqy-ui/tooling/build.mjs --project .scratch/S2/frozen-clone \
         --config frameworks/qxqy-ui/tooling/test-fixtures/tetris-rebuild.config.mjs

## 路径解析契约（只在这里改）

| 事实 | 顺序 | 判据 |
|---|---|---|
| 模拟器根 | --sim → QXQY_SIM_ROOT → 内置候选 H:/@home/h/miliastra-beyond-simulator → 报错 | 必须有 studio/index.js |
| 仓库根 | --repo → GSTS_REPO → 从工具目录向上找 src/cli/gsts.ts → 工程兄弟目录 → 内置候选 E:/h/genshin-ts | 必须有 dist/src/cli/gsts.js；dist 落后 src 时警告 |
| 工程根 | --project → QXQY_PROJECT_ROOT → cwd/工具目录向上找 | 必须有 lua/ 目录 |
| 存档根 | --locallow → GSTS_LOCALLOW_DIR → %USERPROFILE%/AppData/LocalLow/miHoYo/原神 | 目录存在 |
| uid | --uid → QXQY_UID → BeyondLocal 下唯一数字目录 | 非唯一时报错并列出候选 |
| 地图 | mapPaths(mapId) | Save_Level/<id>/<id>.gil + 平级 Temp/<id>.gil |

## build 配置（--config 的 ESM 默认导出）

    export default {
      projectName: 'mygame',        // 缺省 = 工程目录名
      main: 'lua/main.lua',
      moduleDirs: ['lua/game'],     // 缺省自动探测 lua/game、lua/tetris
      fingerprintDirs: ['lua'],
      output: { save, gia, metaName },
      templates: [ { kind: 'image', name: 'cell' }, { kind: 'container', name: 'settle', children: [...] },
                   { op: 'remove', id: 'n1' } ],        // 数组顺序 = guid 分配顺序
      server: { hostId: 'n1', removeIds: [...], textboxes: [...] },
      guidPlaceholders: { '__GUID_CELL__': 'cell' },    // 源码占位符 -> 模板名
      constants: {},                                    // 非模板常量替换
      expectGuids: { cell: 1073742105 },                // 构建后强校验
      script: { mainName, modulePrefix, hostAsset: 'server-control-template' },
      stamp: { tagVar, fpVar, nVar },
      luac: { candidates: ['luac5.3','luac53','luac'], maxMainLocals: 190 },
    }

## shots 计划格式（--plan file.json）

    { "screens": [
      { "name": "title", "canvas": "pc-16-9", "steps": [ { "op": "step", "n": 40 } ] },
      { "name": "game",  "canvas": "pc-16-9",
        "steps": [ { "op": "press", "key": "KeyboardCraftspersonKey1" }, { "op": "step", "n": 130 } ] }
    ] }

每屏产物：<out>/<canvas>/<name>.png + <name>.frame.json（nodes/zones/controls/texts/luaErrors/logsTail）
+ <out>/manifest.json。fits 判据：textLayout.fits === false 或 框高 < fontSize*1.45+4 或 textWidth 超框。

## 构建后验（防 Windows 假成功）

主块守卫用 pathToFileURL 归一化（旧写法 'file://' + process.argv[1] 在 Windows 恒 false，
脚本空转却 exit 0）。构建结束必查：save 字节 > 0、mtime 前进、save 内联 BUILD_TAG/MODULE_FP/MODULE_N
与本次计算值一致、GIA 可重新 importGia 且 scripts/templates 数量与配置一致；任一不满足即 exit 1。

## 已知限制

- GIA 整合包字节**不保证跨次运行稳定**（同一 save 连跑两次，save sha 不变，GIA sha 会变）；
  需要可复现字节时以 save 为准（参考实现保存的 save 与我们构建的 save sha 逐字节相同）。
- build 需要 luac5.3/luac53；找不到时给可读错误而不是静默跳过（真机会拒载未编译脚本）。
- 工具链与框架本体分开发布：S3 starter 把 tooling/ 拷进新工程并写自己的 build 配置。
