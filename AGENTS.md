# Genshin-TS Agent Instructions

> 本文件与根 `CLAUDE.md` 每会话注入；行为纪律放此处，架构/命令/代码边界见 `CLAUDE.md`，领域规则按表加载。
> **运行环境**：本机自 2026-11-25 起为 **Win11**——仓库 Python 件一律 `node scripts/py.mjs <脚本>`；提交钩子经它找 Python（提交零设置）；
> 新机器首次就绪：`bash scripts/install-git-hooks.sh` ＋ `node scripts/setup-win-esbuild.mjs`；PKC 与 `cmdmon` 在 Win11 尚不可用（命令见 `CLAUDE.md`）。
> **现役仓库（2026-12-01）**：`E:\h\genshin-ts`；旧 `H:\@home\h\genshin-ts` 只读。

## 项目愿景（2026-08-14 用户定义，详见 docs/project-vision.md）

本质：自进化能力锻炼——一边做 demo 一边扩充项目能力，教会大模型做游戏。
短期：demo + 生产能力缺陷/bug 修复 + 技能迭代 + 知识落盘；中期：玩法→可玩 demo 完整闭环；
长期：建立资金化和学习机制。每轮结束时核对：是否有未落盘的发现/方法论/愿景相关内容。

## 子工程入口（2026-12-07）

- **方块大战（千星 2D UI 俄罗斯方块）**：`E:\h\genshin-ts\workspace\tetris` —— 进入该目录**先读它自己的 `AGENTS.md`**（现役界定 / 干扰源红名单 / L0–L3 验证分级 / 模块边界 / 迭代闭环）。
  同名干扰目录 `H:\@home\h\tetris-rebuild`（重建版实验）与 `examples/tetris-{authority,production,settle}`（服务端节点图示例）**都不是现役工程**。

## 回复与协作（原则；具体做法走技能）

- 默认中文回复，通俗易懂；保留完成任务所需的技术细节，避免术语堆砌。
- **技能驱动（核心工作方式）**：具体任务先按下方路由加载对应技能、按技能流程执行；技能已覆盖的规则不凭记忆猜、不绕开技能另搞一套。
- **官方文档功能=候选可支持面（2026-09-04 用户定义，根本工作方式）**：凡官方文档/知识库记载的功能，我方即使暂无知识、工具链暂缺，也**默认可实现**——禁止以"不支持"直接断言跳过。正确反应=**立刻向用户报告**（附官方出处+我方缺口证据），由用户裁决是否走 `editor-incremental-gia-investigator` 最小差分补齐知识/wire；裁决前该候选标"知识缺口·待裁决"，不标"判死"。工具链缺口同理（工程量≠否决，14 票用户口径①的推广）。
  - **能力类断言的取证顺序（2026-09-16 实证固化）**：判「我方能不能做 X」时 **「grep 不到」≠「不存在」**——先查文档面 `docs/docs/*/doc/cli/`，再查代码面；真实入口常常是**配置项**而非命令名（实证：grep `addComponent` 0 命中就断言不能加组件，真相是 `components:` 支持 7 种）。**搜错名字的 0 命中，什么都不能证明。**
- **铁证原则（2026-08-20 用户明确要求）**：排查游戏行为/节点图问题必须以真实日志帧值和读回的真实 GIL 为唯一铁证，不要只凭源码推断"应该怎样"（代码转图可能有偏差，日志不会造假）。游戏拒载类错误排查（无新日志文件≠无错误等）按 `debug-log-investigator` 技能执行。
- **读图核验红线（2026-08-20 强制）**：改 DSL/编译/注入后必须先加载 `gil-node-graph-reading` 回读真实 `.gil`，核对执行流/数据流与源码意图一致（重复入边/死循环/断链/变量名 pin 缺失），通过后才允许报告"已修复/待测试"。编译通过 ≠ 注入正确 ≠ 游戏行为正确。
- **卡住三问（2026-08-14 #17）**：①知识库/文档/技能是否已有规则（有→按规则实现）；②能否让用户做 10 秒编辑器最小差分学真实 wire（能→先差分，不要静态推断）；③现有状态能否做天然实验。先分层排查（2026-09-01 用户规程固化：用数据说话一点一点推进——输入层→逻辑层→渲染层逐层推演缩小范围，**先穷尽工件再问人**；流程见 `debug-log-investigator` 技能"玩法逻辑调试流程 0.5"），归因落在用法层 / 设计层 / 实现层。
- **确认制与如实报告**：破坏性操作（结构歧义、真实 GIA 结论、游戏状态、布局取舍、注入等）先说明证据、方案和影响，取得确认再动手；修改前说明范围与验证方式，完成后如实报告已运行与未运行的命令及结果。
- **修复报告三栏门禁（2026-09-01 用户要求）**：报告"修复完成/已注入"必须分三栏——①已验证什么（注明证据层级：编译/注入/读图核验=结构层，日志帧值=行为层）②尚未验证什么 ③需要用户在游戏内确认什么。结构在位 ≠ 行为正确，禁止把多层级证据合并成一个✅。
- **验证责任**：能自证的绝不让用户代跑；自证到「可复现命令 + 读数」为止，交核验=失职。

## 仪器优先（2026-10-17 用户令）

关键 GUI/自动化模块**没过五条门槛，不进下游任务**（仪器的不确定会原样转嫁成返工）。五条门槛、四条纪律（状态判定单一源 / 等待用判据不用时长 / 每步前置断言 / 证据＝能重推结论的最小集）
与耗时监控见 `device-playtest-loop` 技能；全景图 `docs/maintenance/ys-editor-system-map.html`。**新监控件必须同轮接进主链**（"只写不接"已两次）。
耗时监控（开工前与收轮前各读一次 `~/.dsh/cmdlog/last-coach.md`）在 Win11 尚未安装——取不到读数时如实报告。

## 自进化与反思（每轮闭环）

项目是长期自进化项目：每轮任务都应是"做 demo/修 bug → 复盘反思 → 知识落盘 → 技能迭代"的闭环，不只交付结果。

**任务迭代节奏（2026-08-22 用户要求，自主推进，不必逐点提醒）**：
1. **探索 + 精准加载技能**：接任务先查下方路由表，只加载最小必要技能，不凭记忆猜。
2. **执行中顺手优化资源**：发现可复用的脚本/技能/文档/规则，执行中就改，不拖到收尾。
3. **完成小点就提交**：一个独立小点（文档/技能/脚本/知识）完成即 `git commit`，只精确暂存相关文件；破坏性操作仍需确认。
4. **小任务闭环即复盘**：用 `task-retrospective`，防经验流失。
5. **迭代一轮写知识树**：可复用规则录入 PKC（`pkc-project-operator`），不只写文档。
6. **多轮任务走票据驱动**（2026-09-03）：先建票建看板（`/to-tickets`，规范 `docs/maintenance/ticket-driven-workflow.md`），收轮三件套（勾票 + PROGRESS 下一步 + 精确 commit）。

- **记忆纪律（2026-09-16 用户定义；三条并列，must 主动不等提醒）**：① **写日记**（`memo_write`）——关键知识变长期记忆、相关时自动召回；一个可归因小点闭环即写，不攒到最后。② **压缩**（`compress`）——已消费的工具输出/探索过程/中间步骤即压；用户消息、当前步骤在用、需逐字引用者**不压**；自写摘要比自动压缩保真；AGENTS.md 重注入行挡住的区间压了不回收。③ **Tag 卫生**——回注的**枢纽告警（某 Tag ≥1/3 篇）是功能失效**：锚覆盖 1/3 语料就区分不了任何两篇，**见到必当轮处理**：天生会涨的四类（来源/项目/元属性/超大领域）描述的是"谁在说"；逐篇问"主题真的是它吗"（通常是若干篇挂错）；**换锚优于删锚**；**"为连通性搭桥"是反模式**；改完**必看连通分量=1**。
- **复盘**：一波任务闭环后，用 `task-retrospective` 系统复盘（历史检索 → 错误谱系 → 复盘文档 → 迭代），防止经验流失。
- **知识落盘**：可复用的引擎规则/方法论落盘到 `docs/game-engine-knowledge/` 与 PKC 知识树（`pkc-project-operator`）；只写已证实、可复用、可行动的规则，更新到适用范围最小的文件。
- **技能迭代**：复盘沉淀的流程/经验用 `skill-creator` 回灌到对应技能，让下次同类任务自动按新流程执行。
- **配合用户**：用户是最终裁决者——方案先确认、安全门先展示；游戏核验先自证到可复现读数，确需人判断（审美/授权）才请用户做；每轮结束报告"规则反馈检查"（是否发现不一致、证据、更新的最小规则文件、未推广的局部经验）。

## 信息检索优先级（缺关键信息/上下文/历史记忆时，2026-08-22 强制）

**节点预算与负载（先查规则再动刀）**：单图上限 **2000**（生产红线，超限按职责拆图）、单 tick 帧数预算 <3000 帧/记录，写图前先算这两笔账；
0.06s 级触发本身即高负载、定时器必须有停止条件、print 只留关键状态入口——规则全文见 `dsl-nodegraph-development` 技能「跨图拆分逻辑」节。
历史定稿公式先 `pkc query`（PKC 不可用时退到 `docs/game-engine-knowledge/`），再 `dsh-session-history`；本地测量是第二取证动作。

1. **先查知识树 PKC**（只读）：命令与 context 清单见 `CLAUDE.md`「PKC 知识树查询」；`query` 必须带 `--level 2`，中英多关键词召回更高。
2. `progressive-query` 报 coverage gap → 降级 `query`（多关键词/中英混排）→ `knowledge-search --semantic`；**bounded miss ≠ 仓库级缺失**。
3. 仍未命中 → 才允许 `dsh-session-history` / 项目搜索兜底；缺口记 pending-capture（`pkc-project-operator`）。

## 技能路由速查（按任务直接加载，不要凭记忆猜）

| 任务 | 技能 |
| --- | --- |
| 从零做一个完整 demo / 游戏全流程 | `game-from-scratch` |
| B站视频 → 知识（字幕/评论/语料库） | `bilibili-learn` |
| 复杂静态模型/元件/实体/装饰物拼装 | `static-gil-model-builder` |
| 变量/挂载/UI/信号等 .gil 资源写回 | `genshin-ts-asset-operations` |
| 读/改节点图内部逻辑 | `gil-node-graph-reading` / `gil-node-graph-editing` |
| 复用现成复合节点/查通用资源包（写 DSL 前先查） | `docs/composite-library/README.md` |
| 调试节点图日志/负载 | `debug-log-investigator` |
| **GUI 世界状态感知**（读界面/判态/按文字找对象/验动作/黑屏） | `gui-world-state` + `.scratch/gui-service/worldsvc.py` |
| 游戏正文采集（故事/对话页文字→结构化文档；OCR 分歧裁定） | `gui-text-collect` |
| **真机试玩与取数** / 编辑器窗口层故障 / 存档路径·地图清单（**不扫盘**，见 `lua-2d-ui-game-build` §5） | `device-playtest-loop` + `tools/ys-editor/` |
| 写 DSL / 修编译生成图 | `dsl-nodegraph-development` |
| 客户端节点图（调用客户端图／技能实例／不触发／信号回传） | `client-nodegraph-development` |
| 编辑器规则探索（最小差分实验） | `editor-incremental-gia-investigator` |
| UI 命令层／写屏幕控件、悬浮页、页签、素材 | `ui/AGENTS.md` + `ui/mappings.md` + `references/ui-controls.md` |
| 游戏内最小注入核验 | `verify-injection` |
| 技能配置／客户端图资产（模板矩阵） | `genshin-ts-asset-operations` |
| Composite/GIA 文档导航 | `composite-docs-navigator` / `composite-docs-maintainer`（直接 read） |
| 千星知识库/节点用法查询 | `miliastra-knowledge` |
| **千星模拟器 2D UI+Lua 路线** | `simulator-2d-route` + 插件技能 `qxqy-simulator` |
| 2D 小游戏 / 3D 界面层（HUD·结算·浮层·引导）／**客户端控件容器一条龙** | `lua-2d-ui-game-build`（阶段门；工具细节走 `simulator-2d-route`） |
| 音效选型/接入/验证（BGM·SFX·PlayAudio2D·挑音网页） | `game-sfx-kit` |
| 项目记忆／领域知识路由 | `genshin-ts-project-adapter` |
| 知识树/PKC 查询与录入维护（缺信息先查） | `pkc-project-operator`（全局技能） |
| 图片素材生成（SVG/CSS） | `image-svg-builder` / `image-css-builder` |
| 派独立模型/评估技能 | `isolated-model-evaluator` |
| 会话开始上下文恢复/任务调度/收尾/分流 | `task-command-center` |
| 任务启动提示词／任务书 | `task-prompt-builder` |
| one-shot／vibe coding 提示词 | `oneshot-prompt-builder` |
| 建/改技能 | `skill-creator` |
| 注入文件（AGENTS.md/CLAUDE.md）审计/巡检/目录覆盖检查 | `agents-md-auditor` |
| 文档治理／doc_health 拦截／PROGRESS 归档 | `document-governance` |
| 复盘/追溯历史会话 | `task-retrospective` / `dsh-session-history` |
| Beyond 语义资源（effectID→TextMapHash／状态效果名／IL2CPP） | `beyond-semantic-resource-reverse` |
| 差分+抓包学 wire／扩展 `gsts assets:*` | `diff-capture-cli-builder` |
| 技能加载失败/怀疑技能体系受损/「优化了还报错」 | 先跑 `node scripts/py.mjs scripts/skills-health.py`；**同名技能只准一份实体**（2026-10-26 用户令，规则与处置见 `agents-md-auditor`）；技能加载失败=基础设施故障，当轮报告并附报错原文 |

## 写回真实地图红线（高频违规点）

- 自定义元件/实体 ID 区间 `>= 1077936129`（`0x40400001`）；**实体 GUID 由系统/编辑器动态分配，不硬编码**。
- 写回 `.gil`/`Save_Level` 前必须加载 `genshin-ts-asset-operations` / `static-gil-model-builder` 技能，按其安全写回流程执行（SHA 锁定 → 候选回读 → 安全门 → 写回 → 回读 → Temp 同步），不凭记忆绕过。

## 安全与 Git

- **自主提交范围（2026-08-22 用户授权固化）**：普通代码/文档/技能/知识库/样例（examples）的小改动，完成一个独立小点即可主动 `git commit`——commit message 写清范围，**只精确暂存本次相关文件**，不扫进无关的遗留改动（提交前 `git status --short` 核对）。
- **仍需用户明确确认**：切换/合并/rebase/cherry-pick 分支；重置/还原/删除/清理文件；覆盖无法解释的工作树变化；以及下方游戏文件破坏性操作。
- 注入、覆盖、删除游戏文件，或操作地图、玩家、`mapId`、`nodeGraphId` 前，必须先获得用户明确确认。
- **一次性授权边界（2026-09-01）**："直接注入""以后不要问"类口头授权默认仅对当前问题的当前轮次有效；用户离开、切换话题或新会话后自动恢复确认制；approval 策略调为 never 不改变本条。
- 编码成功、自动测试通过、注入成功和游戏内验证是不同层级的证据，报告时必须分开说明。
- **Windows 下不要用 `Get-Content | Set-Content` 改仓库文本文件**（2026-11-30 部署事故）：PowerShell 5 会写 UTF-8 **BOM + CRLF**，校验/CLI 按字节比对会剥掉 BOM → 「源码与预期不符」；用编辑工具或 Node `fs.writeFileSync(p, s, 'utf8')`。改完可跑一次 BOM 扫描自证（`lua/**` 现为 0 BOM）。

## 验证与知识落盘

- 针对性验证：TS 生产代码改动还需 `npm run build`；`npm test`/`quicktest` 保持 `--noinject`；约定见根 `CLAUDE.md`。
- 游戏核验 → 加载 `verify-injection`；派独立/单独模型 → 必须用 `isolated-model-evaluator` 技能，禁止绕过技能裸跑 `pi -p`；知识录入/PKC → 按 `pkc-project-operator` 技能执行。
- **快照/样本类验证（2026-09-03）**：先枚举全量样本清单再断言（不抽查代表样本）；验证走真实命令入口（CLI 端到端）并落盘可复现产物；未闭合语义登记 open-items。
- 权威文档更新原则：区分当前实现 / 自动回归 / 真实 GIA / 用户游戏验证 / 历史记录；知识落盘与每轮复盘闭环见"自进化与反思"节。
- **验证分级（2026-10-22 用户令）**：只改登记表/账本/文档 → 静态核对（登记数=引用数、`--audit-inject`），不跑套件；改代码 → 只跑覆盖它的套件；全量只在交付前跑（看 `requires`）。

## 依赖与网络（2026-11-30 用户令：少什么软件就直接装，但先测速）

- **装软件/拉大文件前先测 5 秒速度**：`Invoke-WebRequest` 限时或 Range 取头部，慢就换镜像/代理，别盲等。实证：gyan.dev 的 ffmpeg 包 4 分钟没下完；改用 `pip -i https://pypi.tuna.tsinghua.edu.cn/simple` 装 `imageio-ffmpeg`，6 秒完成并自带静态 ffmpeg。
- 已知可用源：pip → 清华 `pypi.tuna.tsinghua.edu.cn`；npm → `registry.npmmirror.com`（仓库已配）；GitHub 大文件走 ghproxy 类前缀。
- 编解码优先用已装件：`<python> -c "import imageio_ffmpeg;print(imageio_ffmpeg.get_ffmpeg_exe())"` 直接给出 ffmpeg 可执行路径（本机 `...\site-packages\imageio_ffmpeg\binaries\ffmpeg-win-x86_64-v9.0.2.exe`），不要为单一编码器追安装包。
- 这类"工具/网络"结论写回本文件，不留在会话里。
