# 两幅可重新拟合的场景

> doc-type: R
> status: active
> updated: 2026-12-25

[灯塔与鳐鱼](sea.png)和[林鹿与灯屋](forest.png)为本套件用图片模型独立生成的横向插画。按 1600 × 900 构图，两侧放叙事焦点，中央让给棋盘，场景不含文字、游戏角色、操作区或截图。浏览器与模拟器使用同一份 [海港图元](sea.lua) 或 [森林图元](forest.lua)。原图仅用于美术审阅与重新拟合。

在宿主仓库根目录运行下列命令，`QXQY_SIMULATOR` 指向已有模拟器。输出请给新文件名。

```powershell
rustc -O workspace/tetris/tools/fit-primitives.rs -o .scratch/fit-scene.exe
node frameworks/qxqy-ui/tooling/fit-scene.mjs .scratch/fit-scene.exe frameworks/qxqy-ui/art/sea.png .scratch/new-sea.lua
```

拟合器沿用方块大战的 [Rust 求解器](../../../workspace/tetris/tools/fit-primitives.rs)，输入 480 × 270 不透明像素。棋盘遮挡区域的权重从 255 降至 24，两边保留细节。固定种子 2947353，两份各 2440 个矩形或椭圆。每份首行保存原图 SHA-256。建房、点击和粒子更新时保留已画的背景。更换插画后，还要复核画板遮挡、焦点位置、实机帧时和长宽比。图元数不能直接换算成帧率。
