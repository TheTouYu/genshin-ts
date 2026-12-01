# frameworks/qxqy-ui/templates/

starter 骨架模板目录。**内容由 S3 填充**（本目录当前只有本说明）；S2 只落地复制机制。

## 使用

\`\`\`bash
node scripts/bootstrap-game.mjs --name my-game --dir ../my-game --profile 2d --template 2d-ui --dry-run
node scripts/bootstrap-game.mjs --name my-game --dir ../my-game --profile 2d --template 2d-ui
\`\`\`

- 模板名 = 本目录下的子目录名（小写字母/数字/短横）。
- 解析顺序：\`<repo>/frameworks/qxqy-ui/templates/<name>\` → \`<repo>/templates/<name>\`。
- 规则：
  - 模板目录必须是**非空**（空目录直接报错，不允许"装了等于没装"）；
  - 模板内文件按相对路径复制到目标工程根；
  - 目标已存在的文件默认**跳过**（\`--force\` 才覆盖）——所以生成器写的 AGENTS.md / README.md / docs/CURRENT.md 不会被模板静默顶掉；
  - \`--dry-run\` 只打印 \`would-copy <rel>\` 计划，不创建任何东西。

## 2d-ui 期望内容（S3 交付）

- \`lua/main.lua\` + \`lua/game/*.lua\`（重建版宿主形态：main 只装配，APP 驱动 tick/draw）
- \`tooling/\`（build/runner/shots + 本项目 build 配置；从 frameworks/qxqy-ui/tooling 复制后改配置）
- \`tests/\`（L0 单测 + 模拟器 L1 用例骨架）
- \`docs/\`（CURRENT/需求矩阵/屏清单骨架）
- \`README.md\` / \`AGENTS.md\`（阶段门 + 验收命令；grep tetris 业务词必须为 0）
