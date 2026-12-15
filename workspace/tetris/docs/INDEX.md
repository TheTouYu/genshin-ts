# docs/INDEX.md —— 文档总目录（2026-12-07 立）

> 状态：入口已更新；下方旧表保留作历史导航，旧版“现役”、v7、双图和大小统计不代表当前状态。
> 来源：项目受管入口与交接记录
> 最近校验：2026-12-15
> 适用范围：方块大战 v14 单房单场

## 当前入口

- 先找[可复用的工具和测试](REUSE.md)，现场版本、地图与待验风险看[交接首节](HANDOFF-multiplayer-20261205.md)，进度看[验收清单](PROGRESS-v14.md)。
- 改玩法看[规则](multiplayer-rules-v1.md)与[单场修订](room-v14-20261214.md)；查实现看[房间协议](room-wire-v14.md)、[同步预算与容量](multiplayer-capacity-20261214.md)。

## 一、早期入口快照（历史）

| 文件 | 大小 | 更新 |
|---|---|---|
| `ARCH.md` | 21KB | 2026-11-02 |
| `HANDOFF-20261210-v13-lobby-gate-next.md` | 14KB | 2026-12-10 |
| `HANDOFF-20261210-mp-playtest-fails.md` | 26KB | 2026-12-10 |
| `HANDOFF-multiplayer-20261205.md` | 13KB | 2026-12-05 |
| `README.md` | 51KB | 2026-11-28 |
| `multiplayer-rules-v1.md` | 24KB | 2026-12-07 |
| `multiplayer-server-data.md` | 8KB | 2026-12-07 |
| `multiplayer-server-graph.md` | 12KB | 2026-12-07 |
| `数值策划.md` | 46KB | 2026-10-25 |

- 设计真源：`multiplayer-rules-v1.md`（v7）
- 交接/下一步：**`HANDOFF-20261210-v13-lobby-gate-next.md`**（v1.3 大厅+准备闸，等真机反馈；旧 `HANDOFF-20261210-mp-playtest-fails.md` = P01–P26 问题清单）
- 模块契约：`ARCH.md`
- 服务端大厅图（实现状态/落地命令/偏差/工具链坑）：`multiplayer-server-graph.md`
- 数值唯一来源：`数值策划.md`
- 工程入口规则：上级目录 `AGENTS.md`

## 二、参考（设计依据，不描述现状）

| 文件 | 大小 | 更新 |
|---|---|---|
| `PRODUCTION-CHECKLIST.md` | 5KB | 2026-11-03 |
| `characters-design.md` | 50KB | 2026-10-29 |
| `combat-framework.md` | 33KB | 2026-11-26 |
| `copy-v4.md` | 70KB | 2026-10-29 |
| `genshin-copy-design.md` | 16KB | 2026-10-28 |
| `v5-layout-spec.md` | 6KB | 2026-10-29 |
| `v5-skill-fx-spec.md` | 29KB | 2026-10-29 |
| `v6-talent-design.md` | 42KB | 2026-10-29 |

## 三、历史归档（记录某版本/某次事故，**禁止当现状**）

| 文件 | 大小 | 更新 |
|---|---|---|
| `PLAN-v6.16-production.md` | 5KB | 2026-11-02 |
| `ai-v4-report.md` | 7KB | 2026-10-29 |
| `bugs-device-2026-10-31.md` | 9KB | 2026-10-31 |
| `deploy-win11-20261125.md` | 3KB | 2026-11-26 |
| `help-redesign.md` | 7KB | 2026-10-28 |
| `release-v637.md` | 7KB | 2026-11-28 |
| `release-v638.md` | 8KB | 2026-11-28 |
| `release-v650.md` | 4KB | 2026-11-29 |
| `release-v651.md` | 18KB | 2026-12-01 |
| `retro-v650-20261130.md` | 5KB | 2026-11-30 |
| `retro-v651-20261130.md` | 6KB | 2026-11-30 |
| `retro-v662-20261201.md` | 6KB | 2026-11-30 |
| `retro-v666-incident-20261201.md` | 5KB | 2026-12-01 |
| `roster-mobile-text-20261125.md` | 6KB | 2026-11-26 |
| `ultrawide-ready-fix-20261125.md` | 5KB | 2026-11-26 |
| `v2-ai-design.md` | 10KB | 2026-10-27 |
| `v2-device-checklist.md` | 8KB | 2026-10-27 |
| `v2-feedback-retro.md` | 12KB | 2026-10-28 |
| `v2-modes-design.md` | 24KB | 2026-10-27 |
| `v2-perf-analysis.md` | 12KB | 2026-10-27 |
| `v2-plan.md` | 16KB | 2026-10-27 |
| `v2-t0-step1-map.md` | 15KB | 2026-10-27 |
| `v5-aesthetic-review.md` | 4KB | 2026-10-29 |
| `v5-ai-plan.md` | 11KB | 2026-10-29 |
| `v5-delivery-report.md` | 14KB | 2026-10-29 |
| `v5-instrument.md` | 14KB | 2026-10-29 |
| `v6-copy.md` | 10KB | 2026-10-29 |
| `v6-talent-verify.md` | 20KB | 2026-10-29 |
| `v624-error-prevention.md` | 6KB | 2026-11-17 |
| `关卡创意企划书.md` | 15KB | 2026-11-03 |
| `音效库采集-前5条.md` | 2KB | 2026-10-26 |
| `音效资产目录.md` | 11KB | 2026-10-26 |

## 四、图片与出图目录

| 目录 | 内容 | 现状 |
|---|---|---|
| `docs/cur-game.png` / `cur-dual.png` | **现场生成的现网基准图** | ✅ 唯一合法基准 |
| `docs/shots/t1-mp/` | 多人设计出图（版面矩阵/开局流程/正式运行态草案） | 风格草案，非真机 |
| `docs/shots/t2-mp/` | 本轮（12-07）出图：表现层特效 fx-* / 名字牌观战 pair-* spectator / 多人结算 settle-* | 风格草案，非真机；**由真模块拼装生成**（见 `.scratch/mp-proto/render/README.md`） |
| `docs/shots/_archive-20261201/dual-audit/` | 2026-12-01 旧截图（已归档） | ❌ 历史，禁止当基准（见 `docs/shots/BASELINE.md`） |
| 其余 `docs/shots/**` | 历次出图留档 | 历史 |
