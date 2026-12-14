# server-v14 注入命令（给 lead；真实地图注入是破坏性操作，需你按确认制执行）

前提：
- 成就表追加 id 7/8/9（7=全控、8=行动手、9=旋转手），确认「允许房间内游玩结算成就」已勾。
- 复用现役 tetris_mp_msg 信号与 4 个玩家变量（tetris_lobby_state/_seats/_seats_hi/_me）；不新建信号/变量/图。
- 客户端需知：**server 现在按 PICK 的 teamPref/rolePref 排序分队**（room 若仍有"按玩家号升序"的模拟/测试需改）；**并发邀请上限 3**；64/65/66 下一拍 1Hz 发（三类互不覆盖，同类同秒仍可覆盖）。

## 0. 编译与结构核验（不写地图）
    cd <hostRoot>   # E:/h/genshin-ts
    GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/v14-server/candidate/BeyondLocal \
      node dist/src/cli/gsts.js --config workspace/tetris/server-v14/gsts.config.ts --noinject
    node workspace/tetris/server-v14/tools/verify-graph.mjs       # 期望 ALL PASS: 129
    node workspace/tetris/server-v14/tools/room-model.test.mjs    # 期望 ALL PASS: 77

## 1. 隔离候选注入（不碰真实存档；本轮已执行）
    mkdir -p workspace/tetris/.scratch/v14-server/candidate/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741834
    cp "$LOCALAPPDATA/../LocalLow/miHoYo/原神/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741834/1073741834.gil" \
       workspace/tetris/.scratch/v14-server/candidate/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741834/1073741834.gil
    GSTS_BEYOND_LOCAL_ROOT=workspace/tetris/.scratch/v14-server/candidate/BeyondLocal \
      node dist/src/cli/gsts.js --config workspace/tetris/server-v14/gsts.config.ts
    node dist/src/cli/gsts.js assets:mounts list --gil \
      workspace/tetris/.scratch/v14-server/candidate/BeyondLocal/110170759/Beyond_Local_Save_Level/1073741834/1073741834.gil

本轮实测：注入 ok2 fail0（run 95ms / graph 68ms）；回读 graphs=1073741825,1073741827(_GSTS_lobby),1073741826(_GSTS_run) @1094713345；GIA 1991/502；真实存档 sha256 f745491e… 未变。

## 2. 真实地图注入（破坏性；lead 确认后执行）
    cd <hostRoot>
    node dist/src/cli/gsts.js --config workspace/tetris/server-v14/gsts.config.ts
    node dist/src/cli/gsts.js assets:mounts list --map-id 1073741834
    node dist/src/cli/gsts.js assets:node-graphs read --map-id 1073741834 --graph 1073741827 | head -5
    node dist/src/cli/gsts.js assets:node-graphs read --map-id 1073741834 --graph 1073741826 | head -5

注入后硬门禁（AGENTS）：
1) 编辑器重新加载地图再试玩；
2) 读最新 .gia f22 前 30 秒：boot 前无阶段推进/room-tick；boot 后 room-tick ≈1Hz；阶段迁移合法；无成片失败动作；
3) 日志核对 room-tick / room->play / room->play-again / run-end-ok / guide-ok-match / guide-ok-solo；
4) 按 v14 §5 做 8 人两轮（3v3+三方块；7 人全房邀请+四方块+4v4）。
