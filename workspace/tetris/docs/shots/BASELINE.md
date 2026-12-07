# 视觉基准规则（BASELINE）

> 2026-12-06 事故：把 `_archive-20261201/dual-audit/`（2026-12-01 旧截图：紫主题、无技能区）当成"现网基准"，
> 导致整轮出图返工。本文件把规则钉死，避免再犯。

## 唯一合法基准：现场生成

```bash
cd E:/h/genshin-ts/workspace/tetris
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node qxqy/shot-style.mjs game cur   # 单机屏
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node qxqy/shot-style.mjs dual cur   # 双屏
```

产物：`docs/cur-game.png`（单机，1600×900）、`docs/cur-dual.png`（双屏）。
**每次要对照风格就先重跑这两条**——它们永远等于"当前 tetris.save.json 跑出来的样子"。

## 当前风格特征（用作核对清单）

- 草绿浅底 `#EAF6FF` 系；棋盘白面 `COL_EMPTY(252,253,255)`；网格 `modeTheme.plate`；外框 2px `modeTheme.frame`
- 左上角「角色」圆角胶囊；右上「结算·剩 m:ss」绿胶囊 +「回主页」「说明」
- 左下 **真实 Q 技能区**：橄榄圆盘 + 官方图标拟合纹章 + 绿环 + 「纳西妲 Lv1 · 就绪」+ Z 键帽
- 右侧「下一个」竖排预览
- 底部键位行「← → 移动 · ↑ 旋转 · ↓ 软降 · 空格 直落 · G 暂存 · Z 技能 · H 说明」

## 历史目录（禁止当基准）

| 目录 | 日期 | 为什么不能用 |
|---|---|---|
| `_archive-20261201/dual-audit/` | 2026-12-01 | 紫主题、无技能区、无结算胶囊（已归档，禁止当基准） |
| `v646*/` `v64x*/` `v65x*/` | 2026-11 | 逐版本留档 |
| `probe-*/` | 2026-11~12 | 单点问题探针截图 |

## 出图交付必须写清三件事

1. 画布（pc-16-9 / mobile-16-9 / mobile-2400-1080 …）
2. 版本（tetris.save.json 的 meta.name，如 `俄罗斯方块 v6.49 · 12-05 21:19 463ba089`）
3. 谁生成的命令
