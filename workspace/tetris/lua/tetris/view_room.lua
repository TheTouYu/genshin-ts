--[[==========================================================================
 tetris/view_room.lua —— v14 房间屏的纯描述（model → nodes, hits）
 ----------------------------------------------------------------------------
 只回答：当前房间状态在哪个矩形/圆里画什么颜色、写哪几个字、热区在哪里。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config/copy/layers 由 spec 注入）。
 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数；return M。

 屏幕（由 scr_room.model().screen 决定）：
   home      成员 / 活动（房间/单机中/对局中/观战中）/ 当前唯一对局条 / 邀请入口 / 关闭或返回单机
   invites   收到邀请（现在加入 / 本局后加入 / 拒绝） + 我发出的邀请（取消邀请）
             + 发起：邀请全房 / 邀请上局队友 / 邀请观战者
   spectate  观战选择：关注哪一组（全组卡片，点选焦点）/ 申请下一局 / 进入或退出观战
   team      组队投票分工：模式投票（合作/对抗）、分队偏好（自动/队1/队2）、
             分工偏好（自动/行动手/旋转手）、当前分组预览、房主开始准备、离开对局
   ready     准备闸：60 秒倒计时（<=10 秒变红）、已准备名单、还在等待名单（逐人）、
             我准备好了/取消准备、离开对局
   settle    结算：同局重开（全员同意）/ 回大厅（全员同意）两张投票卡 + 已同意/未同意名单；
             两出口互斥；观战申请下一局状态；超时原因
   soloNotice 单机中的小通知（非阻挡，返回 nodes/hits；由 main 叠在单机画面顶部）

 节点字段沿用现役 render 口径：key/name/layer/tpl/pos/size/color/text/font/fcolor/bg/align/
 cursor/on/role/layout/container/hitId/action。热区节点 tpl='hit'、layer='touch'，带 hitId、action、
 cursor + on（只有调用方传了 onHover/onPress/onActivate 才挂；否则只出数据供测试/主入口绑定）。

 坐标：画布中心原点、y 向上；设计板 1280×720，卡 980×640，k=clamp(min(W/1280,H/720),1,2)。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-room-view'

M.LAYER = { panel = 'panel', card = 'card', text = 'card', hit = 'touch', toast = 'toast' }
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }
M.CARD = { W = 980, H = 640, BASE_W = 1280, BASE_H = 720, KMIN = 1, KMAX = 2 }
M.FONT_MIN = { pc = 12, mobile = 13 }
M.FONT = {
  title = 34, eyebrow = 14, section = 16, row = 15, badge = 13, btn = 16,
  foot = 13, count = 44, countUnit = 18, cardTitle = 22, cardDesc = 14, modeName = 26,
  notice = 15, pill = 14, big = 30, mini = 12,
}
M.HIT = { PAD_X = 4, PAD_Y = 4, PRESS_DY = 3 }

-- 共享一份窗口边界：演示盘 306 宽，盘两侧至少各留 19。16:9 时缩窗，宽屏不放大。
function M.windowLayout(W, H)
  local s = math.min(W / M.CARD.BASE_W, H / M.CARD.BASE_H, M.CARD.KMAX)
  local k = math.min(s, (W - 344 * s) / (M.CARD.W + 24))
  local area = (M.CARD.W + 24) * k
  return { k=k, boardX=-area/2, shift=W/2 - (M.CARD.W/2 + 24)*k }
end

-- 版面（设计单位；全文件只有这一张表出现这些数字）
M.LAY = {
  -- 卡骨架（共用）
  titleY = 270, titleW = 840, eyebrowY = 234, ruleY = 212, ruleW = 900,
  footY = -298, footW = 900,
  noticeY = -172, noticeW = 920,
  ctxY = -212, navY = -266,
  -- 通用按钮尺寸
  btnW = 190, btnH = 44, smallW = 132, smallH = 38, navW = 120, navH = 40,
  closeW = 150, closeH = 40,
  -- home
  matchY = 172, matchH = 54, matchW = 904,
  gridColX = { -228, 228 },
  rowWide = 440, rowNarrow = 430,
  rowNameDX = -150, rowNameW = 150, rowBadgeDX = -36, rowBadgeW = 120,
  rowBtnDX = 155, rowBtnW = 96,
  -- invites
  inTitleY = 196, inRowY = 158, inStep = 44, inRowW = 904, inRowH = 40,
  inTextX = -195, inTextW = 500, inBtnX = { 120, 245, 360 }, inBtnW = { 112, 112, 84 },
  outTitleY = -16, outRowY = -48, outStep = 42, outRowH = 36,
  outTextX = -195, outTextW = 560, outCancelX = 360, outCancelW = 120,
  -- spectate
  specSumY = 174, groupX = { -228, 228 }, groupY = { 90, -42 }, groupW = 420, groupH = 112,
  groupNameY = 34, groupLineY = { 6, -20, -46 }, groupRoleW = 90,
  focusAllX = -330, focusAllY = -128, focusAllW = 140, focusAllH = 38,
  nextInfoY = -128, nextInfoW = 600, nextInfoX = 40,
  -- team
  modeX = { -205, 205 }, modeY = 72, modeW = 370, modeH = 158,
  modeNameY = 46, modeDescY = 16, modeDesc2Y = -8, modeVotesY = -38,
  pickLabelX = -372, pickLabelW = 144,
  pickX = { -210, -80, 50 }, pickW = 120, pickH = 38,
  pickTeamY = -62, pickRoleY = -110,
  previewX = 290, previewW = 290, previewTitleY = -22, previewY = { -48, -76, -104, -132 },
  -- ready
  countY = 142, countW = 470, countH = 68,
  progY = 88, progW = 420, progH = 40,
  readyColX = { -228, 228 }, readyColW = 420, readyHeadY = 48, readyHeadH = 30,
  readyRowY = 18, readyStep = 24, readyRowH = 24,
  -- settle
  settleSumY = 176, settleSumYResult = 196,
  voteCardY = { 96, -32 }, voteCardYResult = { 58, -48 },
  voteCardW = 904, voteCardH = 108, voteCardHResult = 96,
  voteTitleX = -256, voteTitleW = 360,
  voteTextX = 108, voteTextW = 350,
  voteBtnX = 366, voteBtnW = 144, voteBtnH = 42,
  resultY = 146, resultW = 904, resultH = 72,
  resultTitleX = -256, resultTitleW = 340, resultScoreX = 140, resultScoreW = 420,
  resultDetailDY = -18, resultDetailW = 880,
  settleHintY = -112,
  -- solo notice（绝对画布坐标；顶部小条）
  soloW = 900, soloH = 68, soloTopGap = 64,
}

-- ===== 文案键名（语义位 → room.* 点路径；config 未加 room 段时由 M.TEXT 兜底）=====
M.COPY_KEY = {
  title = { home = 'room.title.home', invites = 'room.title.invites', spectate = 'room.title.spectate',
    team = 'room.title.team', ready = 'room.title.ready', settle = 'room.title.settle',
    soloNotice = 'room.title.soloNotice' },
  eyebrow = { home = 'room.eyebrow.home', invites = 'room.eyebrow.invites',
    spectate = 'room.eyebrow.spectate', team = 'room.eyebrow.team',
    ready = 'room.eyebrow.ready', settle = 'room.eyebrow.settle',
    soloNotice = 'room.eyebrow.soloNotice' },
  act = { room = 'room.activity.room', solo = 'room.activity.solo',
    match = 'room.activity.match', spectate = 'room.activity.spectate' },
  tabs = { home = 'room.tabs.home', invites = 'room.tabs.invites', spectate = 'room.tabs.spectate' },
  close = { solo = 'room.close.solo', room = 'room.close.room' },
}

-- ===== 缺省文案（改文案优先接 config.COPY.room；缺键才落这里）=====
M.TEXT = {
  room = {
    title = { home = '多人联机', invites = '邀请队友', spectate = '观战选择',
      team = '组队与分工', ready = '准备开始', settle = '本局结算', soloNotice = '收到邀请' },
    eyebrow = { home = '发起组队 → 邀请队友 → 房主开始准备', invites = '邀请 20 秒内有效 · 可以取消已发出的邀请',
      spectate = '全房唯一对局 · 选择关注的组', team = '组队投票 · 按偏好分队/分工（同优先级按玩家号升序）',
      ready = '先练习，再点「我准备好了」', settle = '和队友再来一局，或直接退出房间回主页',
      soloNotice = '单机中 · 非阻挡通知' },
    tabs = { home = '房间', invites = '邀请', spectate = '观战' },
    close = { solo = '返回单机', room = '退出房间 · 回主页' },
    activity = { room = '房间', solo = '单机中', match = '对局中', spectate = '观战中' },
    mark = { me = '（你）', host = '房主', ready = '√', wait = '○' },
    home = {
      matchFmt = '当前对局：%s · %d 人 · %s',
      noMatch = '还没有队伍 · 选合作或对抗，也可以直接邀请好友一起合作',
      memberFmt = 'P%d %s',
      inviteBtn = '邀请', invitedBtn = '已邀请', inMatchBtn = '已加入', spectateBtn = '观战',
      hostTag = '房主',
      hint = '点成员旁的「邀请」发起组队 · 最小化仍在房间内，退出房间后可玩单机',
      inviteBanner = '收到 %d 条邀请 · 点底部「邀请」查看',
    },
    mode = { coop = '合作 vs AI', pvp = '分组对抗',
      coopShort = '合作', pvpShort = '对抗',
      coopDesc = '共用棋盘 · 每两人一组（行动手/旋转手）· 奇数尾全控',
      pvpDesc = '双方各一盘 · 前半队1后半队2 · 1v1 各自全控',
      coopDesc1 = '共守一盘 · 每 2 人一组',
      coopDesc2 = '第1行动手 · 第2旋转手 · 奇数尾全控',
      pvpDesc1 = '双方各一盘 · 前半队1 后半队2',
      pvpDesc2 = '1v1 各自全控 · 其余每 2 人一组' },
    stage = { VOTE = '正在组队', PLAY = '练习准备', RUN = '对局中', SETTLE = '结算',
      NONE = '无' },
    open = { coop = '合作组队', pvp = '对抗组队', solo = '去玩单机' },
    match = { join = '加入对局', spectate = '观战', enter = '进入对局', back = '返回观战',
      exitSpec = '退出观战', enterSpec = '进入观战', leave = '离开对局', full = '已满员' },
    spectate = {
      summaryFmt = '%s · %d 人 · %s · 房主 P%d',
      focusAll = '全场',
      groupFmt = '队伍%d · 组%d',
      groupSoloFmt = '队伍%d · 单人全控',
      team1 = '队伍1', team2 = '队伍2',
      roleAct = '行动手', roleRot = '旋转手', roleSolo = '全控',
      lineFmt = '%s P%d %s',
      nextBtnOn = '已申请下一局', nextBtnOff = '申请下一局',
      nextInfoFmt = '申请下一局：%s',
      nextNone = '暂无观战者申请下一局',
      enter = '进入观战', exit = '退出观战', back = '返回观战',
      hint = '点卡片选择关注组 · 观战只能看，不能操作 · 申请下一局在下一轮并入',
      noMatch = '当前没有可观看的对局',
    },
    team = {
      modeTitle = '投票模式', votesFmt = '%d 票', mine = '你的选择',
      pickTeam = '分队偏好', pickRole = '分工偏好',
      auto = '自动', team1 = '队1', team2 = '队2',
      roleAuto = '自动', roleAct = '行动手', roleRot = '旋转手',
      previewTitle = '当前分组预览 · 开局时排定',
      previewPair = '组%d %s：%s（行动手） / %s（旋转手）',
      previewSolo = '组%d %s：%s（单人全控）',
      hostBtn = '开始准备', notHost = '等待房主开始',
      hostHint = '你是房主 · 队友到齐后，点「开始准备」让大家进入练习',
      guestHint = '选择想加入的队伍和分工，或直接最小化，等房主开始',
      leave = '离开对局', invite = '邀请成员',
      pvpNeed = '对抗至少 2 人',
      hint = '不选就自动分配 · 仅对抗分队 · 想共操请选同队和不同分工 · 冲突时玩家号小的优先',
    },
    ready = {
      countFmt = '%d / %d 秒', countTitle = '准备倒计时',
      readyFmt = '已准备 %d/%d', waitFmt = '还在等待：%s',
      readyHead = '已准备名单', waitHead = '还在等待',
      emptyReady = '还没有人准备好', allReady = '全员已准备 · 即将开始',
      btnReady = '我准备好了', btnCancel = '取消准备', btnPending = '等待服务器确认…',
      readyMark = '已准备', waitMark = '未准备',
      leaveVote = '回大厅投票',
      timeoutSoon = '倒计时结束仍未全员准备将返回房间（已准备者不会被误判）',
      leave = '离开对局',
      spectator = '观战中 · 准备由本局玩家确认',
      hint = '已准备名单实时可见 · 全员准备好后进入对局',
    },
    settle = {
      summaryFmt = '第 %d 轮 · %s · 本局 %d 人',
      restartTitle = '再来一局', backTitle = '一起回大厅',
      restartDesc = '全员同意 · 保留模式和分工，重新准备',
      backDesc = '超过半数同意 · 全队回房间重新组队',
      agreeFmt = '已同意 %d/%d', agreeListFmt = '已同意：%s', noneAgree = '还没有人同意',
      remainFmt = '未同意：%s', allAgree = '全员同意',
      passedRestart = '全员同意 · 将进入下一轮', passedBack = '已超过半数 · 将回大厅',
      btnAgree = '同意', btnCancel = '取消同意',
      restartBtn = '同意重开', backBtn = '同意回厅',
      spectateFmt = '观战者申请下一局：%s', spectateNone = '暂无观战者申请下一局',
      pendingFmt = '本局结束后加入：%s',
      hint = '以上两项是全队投票，只能选一项。想自己玩？点下方「我先退出」。',
      timeout = '准备超时：已返回房间',
      team1 = '队伍1', team2 = '队伍2', side = '我方', ai = 'AI',
      coopWin = '合作成功！', coopLose = '挑战失败 · AI 获胜',
      pvpWinFmt = '%s 获胜！', draw = '平局',
      resScoreFmt = '%s %d 分 · %s %d 分',
      resDetailFmt = '消行 %d / %d · 结束方式：%s',
      resNoReason = '—',
      reason = { topout = '顶死', time = '时间到', offline = '掉线', draw = '平局' },
      hintleave = '个人退出不用等投票 · 退出后就能玩单机',
    },
    invites = {
      inTitle = '收到邀请', outTitle = '我发出的邀请',
      noneIn = '暂无收到邀请',
      noneOut = '暂无发出的邀请',
      inFmt = '%s 邀请你加入%s',
      outFmt = '已邀请 %s（%s · %d 人）· 等待回应',
      ttlFmt = '剩 %d 秒', expired = '已过期',
      accept = '现在加入', later = '本局后加入', decline = '拒绝',
      cancel = '取消邀请',
      all = '邀请全房', last = '邀请上局队友', spec = '邀请观战者',
      noneTarget = '没有可邀请的成员',
      composeTitle = '发起邀请',
      hint = '接受后进入对应大厅重新投票 · 单机中也可收到邀请',
      kind = { [0] = '对局', [1] = '上局队伍', [2] = '观战' },
      target = { [0] = '全房', [1] = '指定成员', [2] = '上局队友', [3] = '观战者' },
    },
    notice = {
      secondMatch = '已有进行中的对局：第二场已拒绝，当前局不受影响',
      noMatch = '当前没有对局',
      badStage = '当前阶段不能执行这个操作',
      notHost = '只有房主可以开始准备',
      full = '对局人数已满',
      notJoinable = '当前不能加入这场对局',
      inviteNotFound = '邀请已失效',
      inviteExpired = '邀请已过期',
      noTarget = '没有可邀请的成员',
      notAllowed = '你现在不能这样做',
      playersMin = '至少需要 2 名玩家才能开始',
      timeout = '60 秒内未全员准备，已返回房间',
      timeoutHost = '房主离开，对局已中止，已返回房间',
      timeoutPlayers = '人数不足，对局已中止，已返回房间',
      timeoutDetailFmt = '已准备：%s ｜ 未准备：%s',
      readyDone = '已准备', readyCancel = '已取消准备',
      inviteSent = '邀请已发出', inviteCancelled = '邀请已取消',
      inviteAccepted = '已接受邀请', inviteLater = '已预约本局结束后加入',
      inviteDeclined = '已拒绝邀请',
      soloEnded = '单机已结束 · 可加入当前对局',
      phase = { [1] = '对局已发起，等待组队', [2] = '进入准备闸', [3] = '全员准备，对局开始',
        [4] = '已进入结算', [5] = '已通过重开，进入下一轮', [6] = '已回大厅，可重新组队' },
      unknown = '操作未成功',
      inviteAcceptFmt = '%s 接受了邀请',
      inviteDeclineFmt = '%s 拒绝了邀请',
      nextRoundFmt = '%s 申请下一局',
      hostChangeFmt = '房主已变更为 %s',
      restartPassFmt = '全员同意 · 进入下一轮（保留模式与座次）',
      backPassFmt = '已回到多人房间 · 可重新组队',
      matchOpenFmt = '%s 发起了对局',
      startFmt = '进入 60 秒准备闸',
      joinFmt = '%s 加入了对局',
      leaveFmt = '%s 离开了对局',
      inviteCancelFmt = '邀请已取消',
      inviteConflict = '邀请发送失败（编号冲突或同时邀请已满 3 条），请重试',
      playerMin = '至少 2 名玩家',
    },
    solo = {
      noticeTitle = '收到邀请',
      noticeFmt = '%s 邀请你加入%s',
      noticeKind = { [0] = '对局', [1] = '上局队伍', [2] = '观战' },
      join = '立即加入', later = '本局后加入', decline = '拒绝', close = '关闭',
      joinMatch = '已有对局进行中（%s · %d 人）', join = '加入对局', spectate = '观看',
      stay = '继续单机', maybeLater = '已预约本局结束后加入',
      hint = '不打断单机进度 · 关闭后继续单机',
      matchFmt = '%s %d 人',
    },
    welcome = '合作 2 人起 · 对抗 2 人起（1v1）· 4v4 共 8 人 · 每局只开一场',
  },
}

-- ===== 颜色工具 =====
M.parts = function(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end
M.mix = function(c1, c2, k)
  k = k or 0.5
  local _, r1, g1, b1 = M.parts(c1)
  local _, r2, g2, b2 = M.parts(c2)
  local function ch(a, b)
    local v = math.floor(a + (b - a) * k + 0.5)
    if v < 0 then return 0 elseif v > 255 then return 255 end
    return v
  end
  return 255 * 16777216 + ch(r1, r2) * 65536 + ch(g1, g2) * 256 + ch(b1, b2)
end
M.isRed = function(c)
  local _, r, g, b = M.parts(c)
  return r >= 180 and (r - g) >= 100 and (r - b) >= 80
end
M.resolve = function(copy, path)
  local cur = copy
  if type(path) ~= 'string' then return nil end
  for part in string.gmatch(path, '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    local v = cur[part]
    if v == nil and tonumber(part) then v = cur[tonumber(part)] end
    cur = v
  end
  return cur
end
M.leaves = function(tbl, prefix, out)
  out = out or {}
  if type(tbl) ~= 'table' then return out end
  for k, v in pairs(tbl) do
    local key = (prefix and (prefix .. '.') or '') .. tostring(k)
    if type(v) == 'table' then M.leaves(v, key, out) else out[key] = v end
  end
  return out
end

-- ===== hitId 词表（唯一交互寻址口径；view 出 hitId/action，scr_room 分发）=====
M.ID = {
  TAB = { home = 'room.tab.home', invites = 'room.tab.invites', spectate = 'room.tab.spectate' },
  CLOSE = 'room.close',
  MINIMIZE = 'room.minimize',
  SWITCH_WATCH = 'room.switchWatch',
  SOLO_START = 'room.solo.start',
  MEMBER_INVITE = function(pid) return 'room.member.invite.' .. tostring(pid) end,
  INVITE_ALL = 'room.invite.all',
  INVITE_LAST = 'room.invite.last',
  INVITE_SPEC = 'room.invite.spec',
  OPEN_COOP = 'room.open.coop',
  OPEN_PVP = 'room.open.pvp',
  MATCH_JOIN = 'room.match.join',
  MATCH_SPECTATE = 'room.match.spectate',
  MATCH_ENTER = 'room.match.enter',
  SPEC_FOCUS = function(n) return 'room.spectate.focus.' .. tostring(n) end,
  SPEC_NEXT = 'room.spectate.next',
  SPEC_ENTER = 'room.spectate.enter',
  SPEC_EXIT = 'room.spectate.exit',
  PICK_MODE = function(n) return 'room.pick.mode.' .. tostring(n) end,
  PICK_TEAM = function(n) return 'room.pick.team.' .. tostring(n) end,
  PICK_ROLE = function(n) return 'room.pick.role.' .. tostring(n) end,
  START = 'room.start',
  PACE = 'room.pace',
  LEAVE = 'room.leave',
  READY_TOGGLE = 'room.ready.toggle',
  VOTE_RESTART = 'room.vote.restart',
  VOTE_BACK = 'room.vote.back',
  VOTE_CANCEL = 'room.vote.cancel',
  INVITE_ACCEPT = function(id) return 'room.invite.accept.' .. tostring(id) end,
  INVITE_LATER = function(id) return 'room.invite.later.' .. tostring(id) end,
  INVITE_DECLINE = function(id) return 'room.invite.decline.' .. tostring(id) end,
  INVITE_CANCEL = function(id) return 'room.invite.cancel.' .. tostring(id) end,
  INVITE_CLOSE = 'room.invite.close',
  SOLO_JOIN = 'room.solo.join',
  SOLO_STAY = 'room.solo.stay',
}

M.parseId = function(id)
  local s = tostring(id or '')
  if s:sub(1, 5) ~= 'room.' then return nil, nil end
  local rest = s:sub(6)
  if rest == 'tab.home' then return 'tab', 'home' end
  if rest == 'tab.invites' then return 'tab', 'invites' end
  if rest == 'tab.spectate' then return 'tab', 'spectate' end
  if rest == 'close' then return 'close', nil end
  if rest == 'minimize' then return 'minimize', nil end
  if rest == 'switchWatch' then return 'switchWatch', nil end
  if rest == 'solo.start' then return 'soloStart', nil end
  local pid = rest:match('^member%.invite%.(%d+)$')
  if pid then return 'memberInvite', tonumber(pid) end
  if rest == 'invite.all' then return 'inviteAll', nil end
  if rest == 'invite.last' then return 'inviteLast', nil end
  if rest == 'invite.spec' then return 'inviteSpec', nil end
  if rest == 'open.coop' then return 'open', 0 end
  if rest == 'open.pvp' then return 'open', 1 end
  if rest == 'match.join' then return 'matchJoin', nil end
  if rest == 'match.spectate' then return 'matchSpectate', nil end
  if rest == 'match.enter' then return 'matchEnter', nil end
  local fn = rest:match('^spectate%.focus%.(%d+)$')
  if fn then return 'spectateFocus', tonumber(fn) end
  if rest == 'spectate.next' then return 'spectateNext', nil end
  if rest == 'spectate.enter' then return 'spectateEnter', nil end
  if rest == 'spectate.exit' then return 'spectateExit', nil end
  local mn = rest:match('^pick%.mode%.(%d+)$')
  if mn then return 'pickMode', tonumber(mn) end
  local tn = rest:match('^pick%.team%.(%d+)$')
  if tn then return 'pickTeam', tonumber(tn) end
  local rn = rest:match('^pick%.role%.(%d+)$')
  if rn then return 'pickRole', tonumber(rn) end
  if rest == 'pace' then return 'pace', nil end
  if rest == 'start' then return 'start', nil end
  if rest == 'leave' then return 'leave', nil end
  if rest == 'ready.toggle' then return 'readyToggle', nil end
  if rest == 'vote.restart' then return 'voteRestart', nil end
  if rest == 'vote.back' then return 'voteBack', nil end
  if rest == 'vote.cancel' then return 'voteCancel', nil end
  local a = rest:match('^invite%.accept%.(%d+)$')
  if a then return 'inviteAccept', tonumber(a) end
  local l = rest:match('^invite%.later%.(%d+)$')
  if l then return 'inviteLater', tonumber(l) end
  local d = rest:match('^invite%.decline%.(%d+)$')
  if d then return 'inviteDecline', tonumber(d) end
  local c = rest:match('^invite%.cancel%.(%d+)$')
  if c then return 'inviteCancel', tonumber(c) end
  if rest == 'invite.close' then return 'inviteClose', nil end
  if rest == 'solo.join' then return 'soloJoin', nil end
  if rest == 'solo.stay' then return 'soloStay', nil end
  return nil, nil
end

M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit
  local COPY = spec.copy or (cfg.COPY) or {}
  local TH = cfg.THEME or {}
  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  local COL = {
    card = TH.panel or C(255, 255, 253, 248),
    paper = TH.card or C(255, 255, 255, 255),
    ink = TH.textMain or C(255, 58, 74, 62),
    sub = TH.textSub or C(255, 70, 82, 69),
    dim = TH.textDim or C(255, 85, 94, 82),
    gold = TH.gold or C(255, 246, 226, 150),
    goldDeep = TH.goldDeep or C(255, 176, 130, 46),
    bezel = TH.bezel or C(255, 214, 226, 190),
    hint = TH.hint or C(255, 82, 108, 88),
    red = cfg.COL_RED or C(255, 240, 80, 90),
    blue = cfg.COL_BLUE or C(255, 70, 130, 240),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    cyan = cfg.COL_CYAN or C(255, 60, 220, 240),
    yellow = cfg.COL_YELLOW or C(255, 245, 210, 60),
    orange = cfg.COL_ORANGE or C(255, 245, 160, 60),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    bg = cfg.COL_BG or C(255, 232, 241, 250),
    white = C(255, 255, 255, 255),
    black = C(255, 0, 0, 0),
  }
  COL.softBlue = M.mix(COL.paper, COL.blue, 0.14)
  COL.softRed = M.mix(COL.paper, COL.red, 0.12)
  COL.softGreen = M.mix(COL.paper, COL.green, 0.16)
  COL.softGold = M.mix(COL.paper, COL.gold, 0.28)
  COL.softGray = M.mix(COL.paper, COL.gray, 0.14)
  COL.softCyan = M.mix(COL.paper, COL.cyan, 0.14)

  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 50
  end
  if L and L.order then
    for _, name in pairs(M.LAYER) do pcall(L.order, name) end
  end

  local S = {}
  S.COL = COL
  S.LAY = M.LAY
  S.copy = function(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.hasCopy = function(path) return M.resolve(COPY, path) ~= nil end
  S.fontOf = function(design, k, device)
    local minF = M.FONT_MIN[device or 'pc'] or M.FONT_MIN.pc
    local r = math.floor((tonumber(design) or 16) * (k or 1) + 0.5)
    if r < minF then r = minF end
    return r
  end

  -- ===== 节点工厂（与 view_lobby / render 同口径）=====
  local function shape(key, x, y, w, h, color, s, layer, role, layout, container)
    local n = { key = key, name = key, layer = layer or M.LAYER.card, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if s then n.image = { s = s } end
    if container then n.container = true end
    return n
  end
  S.shape = shape

  local function label(key, x, y, w, str, font, color, layer, role, layout, align)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = layer or M.LAYER.text, align = align or 'Middle' }
      node.role = role
      node.layout = layout
    else
      local h = math.ceil(font * 1.45 + 6)
      node = { key = key, name = key, layer = layer or M.LAYER.text, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0, align = align or 'Middle', valign = 'Middle', role = role, layout = layout }
    end
    return node
  end
  S.label = label

  local function pill(key, x, y, w, h, color, layer, role, layout)
    if w == h then
      return { shape(key .. 'B', x, y, w, h, color, 'circle', layer, role, layout) }
    end
    local horizontal = w > h
    local d = math.min(w, h)
    local mid = math.abs(w - h)
    local dx, dy = horizontal and mid / 2 or 0, horizontal and 0 or mid / 2
    local body = shape(key .. 'B', x, y, horizontal and mid or w, horizontal and h or mid, color, nil, layer, role, layout)
    local first = shape(key .. 'L', x - dx, y - dy, d, d, color, 'circle', layer, role, layout)
    local last = shape(key .. 'R', x + dx, y + dy, d, d, color, 'circle', layer, role, layout)
    first.fill = { mode = 'r360', type = horizontal and 'Bottom' or 'Right', amount = 0.5 }
    last.fill = { mode = 'r360', type = horizontal and 'Top' or 'Left', amount = 0.5 }
    return { body, first, last }
  end

  -- ===== 主动作按钮的内嵌小箭头 =====
  -- 只给常见正向动作（发起组队、加入对局、邀请、开始准备、准备确认）画小箭头；页签、关闭、
  -- 退出、偏好、重置不画。由 o.now 驱动：1.3s 一次「轻轻前移再回位」的脉冲，按压缩回起点。
  -- 箭头是纯装饰：不建热区、不参与命中，底胶囊与文字位置完全不变；留白不够时宁可不画。
  local CTA_PERIOD = 1.3
  local CTA_IDS = {}
  for _, id in ipairs({ M.ID.OPEN_COOP, M.ID.OPEN_PVP, M.ID.MATCH_JOIN, M.ID.MATCH_ENTER,
    M.ID.INVITE_ALL, M.ID.INVITE_LAST, M.ID.INVITE_SPEC, M.ID.START, M.ID.READY_TOGGLE }) do
    CTA_IDS[id] = true
  end
  local function isCtaId(id)
    id = tostring(id or '')
    if CTA_IDS[id] then return true end
    return id:match('^room%.member%.invite%.%d+$') ~= nil
      or id:match('^room%.invite%.accept%.%d+$') ~= nil
  end
  local function ctaPhase(now)
    local t = tonumber(now)
    if not t or t ~= t or t == math.huge or t == -math.huge then return 0 end
    return 0.5 + 0.5 * math.sin((t / CTA_PERIOD) * 2 * math.pi - math.pi / 2)
  end
  -- 视图层不依赖引擎字宽：保守估算（全角 1.0f、大写 0.70f、小写 0.56f、数字 0.58f），
  -- 只用于判断箭头与文字之间有没有足够留白，宁宽勿窄。
  local function estTextW(str, f)
    local w, i, n = 0, 1, #tostring(str or '')
    local s = tostring(str or '')
    while i <= n do
      local b = s:byte(i)
      local len = 1
      if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
      local cp = s:sub(i, i + len - 1)
      if len == 1 then
        if b == 32 then w = w + f * 0.34
        elseif (b >= 48 and b <= 57) or b == 43 or b == 45 or b == 46 then w = w + f * 0.58
        elseif b >= 65 and b <= 90 then w = w + f * 0.70
        elseif b >= 97 and b <= 122 then w = w + f * 0.56
        else w = w + f * 0.40 end
      elseif cp == '·' then w = w + f * 0.55
      else w = w + f * 1.0 end
      i = i + len
    end
    return w
  end

  -- ===== 屏幕构建公共上下文 =====
  local function makeCtx(model, o)
    o = o or {}
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local device = (o.device == 'mobile') and 'mobile' or 'pc'
    local k = math.min(W / M.CARD.BASE_W, H / M.CARD.BASE_H)
    if k < M.CARD.KMIN then k = M.CARD.KMIN elseif k > M.CARD.KMAX then k = M.CARD.KMAX end
    if o.window then k = M.windowLayout(W, H).k end
    local ctx = {
      W = W, H = H, k = k, device = device, model = model or {}, o = o, out = {}, hits = {},
      sPress = o.press, sHover = o.hover, sFocus = o.focus,
    }
    function ctx.px(v) return v * k end
    function ctx.stateOf(id, enabled)
      if enabled == false then return M.STATE.NORMAL end
      if id ~= nil then
        if ctx.sPress ~= nil and ctx.sPress == id then return M.STATE.PRESS end
        if ctx.sHover ~= nil and ctx.sHover == id then return M.STATE.HOVER end
        if ctx.sFocus ~= nil and ctx.sFocus == id then return M.STATE.FOCUS end
      end
      return M.STATE.NORMAL
    end
    function ctx.dyOf(id, enabled)
      return (ctx.stateOf(id, enabled) == M.STATE.PRESS) and -M.HIT.PRESS_DY * k or 0
    end
    -- 按钮底色：normal 用 paper/soft 色，hover 混入 accent，press 变深，focus 混 12%
    function ctx.btnColor(base, st, accent)
      accent = accent or COL.goldDeep
      if st == M.STATE.PRESS then return M.mix(M.mix(base, accent, 0.30), COL.ink, 0.10) end
      if st == M.STATE.HOVER then return M.mix(base, accent, 0.24) end
      if st == M.STATE.FOCUS then return M.mix(base, accent, 0.12) end
      return base
    end
    function ctx.push(list)
      if list.tpl then ctx.out[#ctx.out + 1] = list return end
      for i = 1, #list do ctx.out[#ctx.out + 1] = list[i] end
    end
    function ctx.pill(key, x, y, w, h, color, layer, role, layout)
      ctx.push(pill(key, ctx.px(x), ctx.px(y), ctx.px(w), ctx.px(h), color,
        layer or M.LAYER.card, role, layout))
    end
    function ctx.label(key, x, y, w, str, fontDesign, color, role, layout, align)
      local f = S.fontOf(fontDesign, k, device)
      ctx.out[#ctx.out + 1] = label(key, ctx.px(x), ctx.px(y), ctx.px(w), str, f, color,
        M.LAYER.text, role, layout, align)
    end
    function ctx.btn(key, id, x, y, w, h, text, o2)
      o2 = o2 or {}
      local enabled = o2.enabled ~= false
      local st = ctx.stateOf(id, enabled)
      local accent = o2.accent or COL.goldDeep
      local base = o2.base or COL.paper
      local bg = o2.primary and COL.goldDeep or base
      local fg = o2.primary and COL.white or (o2.color or COL.ink)
      if o2.primary then
        if st == M.STATE.HOVER then bg = M.mix(COL.goldDeep, COL.gold, 0.35)
        elseif st == M.STATE.PRESS then bg = M.mix(COL.goldDeep, COL.ink, 0.22)
        elseif st == M.STATE.FOCUS then bg = M.mix(COL.goldDeep, COL.gold, 0.18) end
      else
        bg = ctx.btnColor(base, st, accent)
      end
      if not enabled then bg = COL.softGray fg = COL.dim end
      local dy = ctx.dyOf(id, enabled)
      local lay = o2.layout or ('btn.' .. tostring(id))
      local squeeze = st == M.STATE.PRESS and 1 or 0
      if enabled and id and o.rebound == id and o.reboundAge then
        local t = o.reboundAge
        squeeze = math.exp(-13*t)*math.cos(32*t)
      end
      ctx.pill(key, x, y + dy, w*(1-0.035*squeeze), h*(1-0.085*squeeze), bg, M.LAYER.card, o2.role or 'button', lay)
      ctx.label(key .. 'T', x, y + dy, w - 12, text, o2.font or M.FONT.btn, fg,
        o2.role or 'button', lay)
      local arrow = o2.arrow
      if arrow == nil then arrow = isCtaId(id) end
      if arrow and enabled and o2.role ~= 'ignoreHit' then
        local f = S.fontOf(o2.font or M.FONT.btn, k, device)
        local p = ctaPhase(o2.now or ctx.o.now)
        if st == M.STATE.PRESS then p = 0 end
        local aw = math.floor(f * 0.52 + 0.5)
        if aw < 5 then aw = 5 end
        local ah = math.floor(aw * 1.15 + 0.5)
        local rr = math.floor(f * 0.45 + 0.5)
        if rr < 7 then rr = 7 end
        local arrowRight = ctx.px(x) + ctx.px(w) / 2 - rr
        local arrowLeft = arrowRight - aw
        local textRight = ctx.px(x) + estTextW(text, f) / 2
        local gapMin = math.max(4, math.floor(f * 0.28 + 0.5))
        local innerL = ctx.px(x) - ctx.px(w) / 2
        if arrowLeft >= textRight + gapMin and arrowLeft >= innerL + 4 then
          local slide = math.max(2, aw * 0.45)
          local acol = o2.primary and M.mix(COL.white, COL.gold, 0.10 + 0.45 * p)
            or M.mix(COL.goldDeep, COL.ink, 0.15 + 0.25 * p)
          local n = shape(key .. 'Arrow', arrowLeft + aw / 2 + p * slide, ctx.px(y) + dy, aw, ah,
            acol, 'triangle', M.LAYER.card, 'btnArrow', lay)
          n.rot = -90
          n.motion = 'ctaArrow'
          ctx.out[#ctx.out + 1] = n
        end
      end
      if o2.role ~= 'ignoreHit' then
        ctx.addHit(key .. 'Hit', id, x, y, w, h, enabled, accent,
          o2.padX or M.HIT.PAD_X, o2.padY or M.HIT.PAD_Y)
      end
      return ctx.out[#ctx.out]
    end
    function ctx.addHit(key, id, x, y, w, h, enabled, accent, padX, padY)
      local px = ctx.px(x)
      local py = ctx.px(y)
      local pw = ctx.px(w) + 2 * (padX or M.HIT.PAD_X) * k
      local ph = ctx.px(h) + 2 * (padY or M.HIT.PAD_Y) * k
      ctx.hits[#ctx.hits + 1] = { id = id, action = id, key = key, x = px, y = py, w = pw, h = ph,
        enabled = enabled ~= false, accent = accent }
    end
    function ctx.cardFrame(titleKey, eyebrowKey, screen)
      local title = S.copy(M.COPY_KEY.title[titleKey]) or ''
      local eyebrow = S.copy(M.COPY_KEY.eyebrow[eyebrowKey or titleKey]) or ''
      local m = ctx.model
      if screen == 'invites' then
        local n = #(m.invites and m.invites.incoming or {})
        if n > 0 then eyebrow = eyebrow .. ' · 收到 ' .. n .. ' 条' end
      end
      if m.match and m.match.isPlayer and m.match.stage == 'VOTE' then
        local host = m.self == m.match.host
        title = title .. (host and '  ·  你是房主' or ('  ·  房主 P' .. tostring(m.match.host)))
        if screen == 'team' then
          eyebrow = host and '邀请队友 → 投票选模式 → 由你开始准备（平票选合作）'
            or '投票选模式（平票选合作）· 选好分工后，等房主开始'
        end
      end
      -- 同层按创建顺序绘制：整块描边必须在底板下，不能把单节点当数组丢掉。
      local hh = M.CARD.H / 2
      ctx.push({
        key = 'roomRim', name = 'roomRim', layer = M.LAYER.panel, tpl = 'cell',
        pos = { 0, 0 }, size = { ctx.px(M.CARD.W + 6), ctx.px(M.CARD.H + 6) },
        color = COL.bezel, image = { s = 'rect' }, container = true, role = 'rim', layout = 'card',
      })
      ctx.push({
        key = 'roomCard', name = 'roomCard', layer = M.LAYER.panel, tpl = 'cell',
        pos = { 0, 0 }, size = { ctx.px(M.CARD.W), ctx.px(M.CARD.H) },
        color = COL.card, image = { s = 'rect' }, container = true, role = 'card', layout = 'card',
      })
      -- 顶部描金条 + 标题 + 眉标 + 分隔线
      ctx.pill('roomTopBar', 0, hh - 10, 820, 5, COL.gold, M.LAYER.card, 'bar', 'title')
      for i, side in ipairs({-1, 1}) do
        local drift = 2 * math.sin((tonumber(ctx.o.now) or 0)*2.8 + i)
        ctx.push(shape('roomStar'..i, ctx.px(side*429), ctx.px(hh-13+drift), ctx.px(17), ctx.px(17),
          COL.gold, 'fourstar', M.LAYER.card, 'bar', 'title'))
        local leaf = shape('roomLeaf'..i, ctx.px(side*447), ctx.px(hh-18), ctx.px(22), ctx.px(10),
          M.mix(COL.green,COL.ink,0.25), 'circle', M.LAYER.card, 'bar', 'title')
        leaf.rot = -side*31
        ctx.push(leaf)
      end
      local LAY = M.LAY
      ctx.label('roomTitle', 0, LAY.titleY, LAY.titleW, title, M.FONT.title, COL.ink, 'title', 'title')
      ctx.label('roomEyebrow', 0, LAY.eyebrowY, 940, eyebrow, M.FONT.eyebrow, COL.dim,
        'eyebrow', 'eyebrow')
      ctx.push(shape('roomRule', 0, ctx.px(LAY.ruleY), ctx.px(LAY.ruleW), 2, COL.goldDeep,
        nil, M.LAYER.card, 'rule', 'rule'))
      -- 结算不混入邀请/观战导航；投票针对全队，个人退房独立可用。
      if screen == 'settle' then
        ctx.btn('roomClose', M.ID.CLOSE, 0, LAY.ctxY, 330, 48,
          m.leaving and '正在退出房间…' or '我先退出 · 回主页玩单机',
          { base = COL.softGold, accent = COL.goldDeep, enabled = not m.leaving })
        return
      end
      ctx.tabBtn('roomTabHome', M.ID.TAB.home, 'home', -368, LAY.navY, 100, 40, screen)
      ctx.tabBtn('roomTabInvites', M.ID.TAB.invites, 'invites', -248, LAY.navY, 120, 40, screen)
      local canSpecTab = m.match ~= nil
      ctx.tabBtn('roomTabSpectate', M.ID.TAB.spectate, 'spectate', -120, LAY.navY, 110, 40,
        screen, canSpecTab)
      if not m.solo and (not m.match or not m.match.isPlayer or m.match.stage == 'VOTE') then
        ctx.btn('roomMin', M.ID.MINIMIZE, 142, LAY.navY, 148, 40, '－ 最小化',
          { base = COL.softGold, enabled = not m.leaving })
      end
      local closeLabel = m.solo and (S.copy(M.COPY_KEY.close.solo) or '返回单机')
        or (S.copy(M.COPY_KEY.close.room) or '退出房间 · 回主页')
      ctx.btn('roomClose', M.ID.CLOSE, 346, LAY.navY, 212, LAY.closeH,
        m.leaving and '正在退出…' or closeLabel, { base = COL.softGray, accent = COL.gray,
          enabled = not (m.leaving or m.joining) })
    end
    function ctx.tabBtn(key, id, tab, x, y, w, h, cur, enabled)
      local on = (cur == tab)
      ctx.btn(key, id, x, y, w, h, S.copy(M.COPY_KEY.tabs[tab]) or tab,
        { base = on and COL.softGold or COL.paper, accent = COL.goldDeep,
          font = M.FONT.pill, enabled = enabled ~= false })
    end
    function ctx.noticeLine(text, y)
      if not text or text == '' then return end
      ctx.label('roomNotice', 0, y or M.LAY.noticeY, M.LAY.noticeW, text, M.FONT.notice,
        COL.goldDeep, 'notice', 'notice')
    end
    function ctx.foot(text)
      ctx.label('roomFoot', 0, M.LAY.footY, M.LAY.footW, text or '', M.FONT.foot, COL.sub,
        'hint', 'foot')
    end
    function ctx.activityName(code)
      local names = { [0] = 'room', [1] = 'solo', [2] = 'match', [3] = 'spectate' }
      return S.copy('room.activity.' .. (names[tonumber(code) or 0] or 'room')) or ''
    end
    function ctx.modeShort(mode)
      return (tonumber(mode) == 1) and (S.copy('room.mode.pvpShort') or '对抗')
        or (S.copy('room.mode.coopShort') or '合作')
    end
    function ctx.stageName(st)
      return S.copy('room.stage.' .. tostring(st or 'NONE')) or tostring(st or '')
    end
    function ctx.roleName(role)
      if role == 'action' then return S.copy('room.spectate.roleAct') or '行动手' end
      if role == 'rotate' then return S.copy('room.spectate.roleRot') or '旋转手' end
      return S.copy('room.spectate.roleSolo') or '全控'
    end
    function ctx.namesJoin(list, names)
      local out = {}
      for _, pid in ipairs(list or {}) do
        out[#out + 1] = (names and names[pid]) or ('P' .. tostring(pid))
      end
      return table.concat(out, '、')
    end
    -- 「P3」或「P3 甲」：名字缺省就是 P<号> 时不再重复拼成 P3 P3
    function ctx.playerLabel(pid, names)
      pid = tonumber(pid) or 0
      local nm = names and names[pid]
      local fallback = 'P' .. tostring(pid)
      if type(nm) ~= 'string' or nm == '' or nm == fallback then return fallback end
      return fallback .. ' ' .. nm
    end
    function ctx.senderLabel(pid, name)
      pid = tonumber(pid) or 0
      local fallback = 'P' .. tostring(pid)
      if type(name) ~= 'string' or name == '' or name == fallback then return fallback end
      return fallback .. ' ' .. name
    end
    return ctx
  end

  -- ===== ① home =====
  local function homeScreen(ctx)
    local m = ctx.model
    local LAY = M.LAY
    local match = m.match
    local rowStart = match and LAY.gridStartMatchY or LAY.gridStartY
    if match then
      local lay = 'homeMatch'
      ctx.pill('roomMatchBar', 0, LAY.matchY, LAY.matchW, LAY.matchH, COL.softGold,
        M.LAYER.card, 'matchBar', lay)
      local hostNm = (match.names and match.names[match.host]) or ('P' .. tostring(match.host))
      local txt = string.format(S.copy('room.home.matchFmt') or '%s · %d 人 · %s',
        ctx.modeShort(match.mode), #match.players, ctx.stageName(match.stage))
      txt = txt .. ' · ' .. (S.copy('room.mark.host') or '房主') .. ' ' .. hostNm
      ctx.label('roomMatchTxt', 0, LAY.matchY, LAY.matchW - 40, txt, M.FONT.row + 2, COL.ink,
        'matchBar', lay)
    else
      ctx.label('roomNoMatch', 0, 176, 860, S.copy('room.home.noMatch') or '',
        M.FONT.section, COL.sub, 'matchBar', 'homeNoMatch')
    end
    -- 成员：按人数自适应两列（n>=2 左右均分，避免右栏空白；n=1 居中单行），行高/步长随列内行数自适应。
    -- 每行右侧「邀请」= 指定成员邀请（无对局时 controller 先 42 OPEN(0) 再 45 INVITE(指定)）。
    local members = m.members or {}
    local nMem = #members
    local rowsPerCol = (nMem <= 1) and 1 or math.ceil(nMem / 2)
    local rowH, step, rowW
    if rowsPerCol <= 4 then
      rowH, step, rowW = 46, 64, LAY.rowWide
    elseif rowsPerCol == 5 then
      rowH, step, rowW = 38, 48, LAY.rowNarrow
    elseif rowsPerCol == 6 then
      rowH, step, rowW = 36, 42, LAY.rowNarrow
    else
      rowH, step, rowW = 34, 38, LAY.rowNarrow
    end
    local topLimit = match and 141 or 152
    local rowStart = topLimit - rowH / 2
    local colXs = (nMem <= 1) and { 0, 0 } or LAY.gridColX
    local invBtnH = rowH - 8
    for i = 1, rowsPerCol do
      for c = 0, 1 do
        local idx = i + c * rowsPerCol
        local mem = members[idx]
        if mem then
          local colX = colXs[c + 1]
          local y = rowStart - (i - 1) * step
          local lay = 'mem' .. idx
          local bg = mem.isMe and COL.softGold or COL.paper
          if mem.activity == 2 then bg = COL.softGreen
          elseif mem.activity == 3 then bg = COL.softCyan
          elseif mem.activity == 1 then bg = COL.softGray end
          ctx.pill('roomMemBg' .. idx, colX, y, rowW, rowH, bg,
            M.LAYER.card, 'memberRow', lay)
          local labelName = mem.name
          local fallback = 'P' .. tostring(mem.id)
          if type(labelName) ~= 'string' or labelName == '' then labelName = fallback end
          if labelName ~= fallback then labelName = fallback .. ' ' .. labelName end
          local nm = labelName .. (mem.isMe and (S.copy('room.mark.me') or '（你）') or '')
          local nameFont = rowH >= 40 and (M.FONT.row + 1) or M.FONT.row
          ctx.label('roomMemNm' .. idx, colX + LAY.rowNameDX, y, LAY.rowNameW, nm,
            nameFont, mem.isMe and COL.goldDeep or COL.ink, 'memberRow', lay)
          local badge = ctx.activityName(mem.activity)
          if match and mem.id == match.host then
            badge = badge .. '·' .. (S.copy('room.mark.host') or '房主')
          end
          ctx.label('roomMemBadge' .. idx, colX + LAY.rowBadgeDX, y, LAY.rowBadgeW, badge,
            M.FONT.badge, COL.sub, 'memberRow', lay)
          if mem.invitable then
            local invited = m.invitedSet and m.invitedSet[mem.id]
            ctx.btn('roomMemInv' .. idx, M.ID.MEMBER_INVITE(mem.id),
              colX + LAY.rowBtnDX, y, LAY.rowBtnW, invBtnH,
              invited and (S.copy('room.home.invitedBtn') or '已邀请')
                or (S.copy('room.home.inviteBtn') or '邀请'),
              { base = invited and COL.softGray or COL.softGold, primary = not invited, accent = COL.goldDeep,
                font = M.FONT.badge, enabled = not invited, padX = 2, padY = 2 })
          end
        end
      end
    end
    if rowsPerCol <= 2 then
      -- 小房通常只有两个人；用名单下方空位说明下一步，而不是等玩家试错。
      local items
      if not match then
        items = {
          { '1   选玩法', '合作打 AI 或分队对抗', COL.softGreen },
          { '2   邀请好友', nMem < 2 and '等好友进入本地图' or '点名字旁的「邀请」', COL.softGold },
          { '3   房主开局', '先选分工，再一起练习', COL.softCyan },
        }
      elseif not match.isPlayer and not m.isSpectator then
        items = {
          { '房主  P' .. tostring(match.host), '由房主开始准备', COL.softGold },
          { match.stage == 'VOTE' and '加入队伍' or '申请下局',
            match.stage == 'VOTE' and '按偏好选分工' or '本局先观战', COL.softGreen },
          { '先看一局', '观战不占操作位', COL.softCyan },
        }
      end
      for i, item in ipairs(items or {}) do
        local x, key = (i-2)*302, 'roomStep' .. i
        ctx.pill(key, x, -70, 282, 104, item[3], M.LAYER.card, 'guide', key)
        ctx.label(key .. 'T', x, -52, 250, item[1], 20, COL.ink, 'guide', key)
        ctx.label(key .. 'S', x, -86, 250, item[2], 15, COL.sub, 'guide', key)
      end
    end
    local cx = { -128, 128 }
    if match then
      local isPlayer = match.isPlayer == true
      local isSpec = m.isSpectator == true
      if not isPlayer and not isSpec then
        ctx.btn('roomCtxJoin', M.ID.MATCH_JOIN, cx[1], LAY.ctxY, 190, 42,
          match.stage == 'VOTE' and '加入组队' or '申请下局并观战', { primary = true, accent = COL.goldDeep })
        ctx.btn('roomCtxSpec', M.ID.MATCH_SPECTATE, cx[2], LAY.ctxY, 190, 42,
          S.copy('room.match.spectate') or '观战', { accent = COL.cyan,
            enabled = match.stageNo >= 1 })
      else
        ctx.btn('roomCtxEnter', M.ID.MATCH_ENTER, cx[1], LAY.ctxY, 190, 42,
          isSpec and (S.copy('room.match.back') or '返回观战')
            or (match.stage == 'VOTE' and '回到组队与分工' or (S.copy('room.match.enter') or '进入对局')),
          { primary = true })
        ctx.btn('roomCtxInvAll', M.ID.INVITE_ALL, cx[2], LAY.ctxY, 190, 42,
          m.invitedAll and '已邀请 · 等待回应' or S.copy('room.invites.all') or '邀请全房',
          { accent = COL.goldDeep, enabled = isPlayer and not m.invitedAll })
      end
    else
      ctx.btn('roomCtxCoop', M.ID.OPEN_COOP, cx[1], LAY.ctxY, 190, 42,
        S.copy('room.open.coop') or '合作组队', { primary = true, accent = COL.green })
      ctx.btn('roomCtxPvp', M.ID.OPEN_PVP, cx[2], LAY.ctxY, 190, 42,
        S.copy('room.open.pvp') or '对抗组队', { accent = COL.red })
    end
    local notice = m.notice and m.notice.text or ''
    if notice == '' and m.soloEnded and m.soloEndPrompt then
      notice = S.copy('room.notice.soloEnded') or '单机已结束 · 可加入当前对局'
    end
    if notice == '' and #((m.invites and m.invites.incoming) or {}) > 0 then
      notice = string.format(S.copy('room.home.inviteBanner') or '收到 %d 条邀请 · 点底部「邀请」查看',
        #m.invites.incoming)
    end
    ctx.noticeLine(notice, LAY.noticeY)
    ctx.foot(S.copy('room.home.hint') or '')
  end

  -- ===== ② invites =====
  local function invitesScreen(ctx)
    local m = ctx.model
    local LAY = M.LAY
    local inv = m.invites or {}
    ctx.label('roomInTitle', -360, LAY.inTitleY, 220, S.copy('room.invites.inTitle') or '收到邀请',
      M.FONT.section, COL.ink, 'section', 'inTitle', 'Left')
    local incoming = inv.incoming or {}
    if #incoming == 0 then
      ctx.label('roomInNone', 0, LAY.inRowY, 860, S.copy('room.invites.noneIn') or '暂无收到邀请',
        M.FONT.row, COL.dim, 'row', 'inNone')
    end
    for i = 1, math.min(4, #incoming) do
      local it = incoming[i]
      local y = LAY.inRowY - (i - 1) * LAY.inStep
      local lay = 'in' .. i
      ctx.pill('roomInBg' .. i, 0, y, LAY.inRowW, LAY.inRowH, COL.softGold,
        M.LAYER.card, 'inviteRow', lay)
      local txt = string.format(S.copy('room.invites.inFmt') or '%s 邀请你加入%s',
        ctx.senderLabel(it.from, it.fromName), it.kindName or '对局')
      local ttlTxt = (it.ttl and it.ttl > 0)
        and string.format(S.copy('room.invites.ttlFmt') or '剩 %d 秒', it.ttl) or ''
      ctx.label('roomInTxt' .. i, LAY.inTextX, y, LAY.inTextW, txt .. ' · ' .. ttlTxt,
        M.FONT.row, COL.ink, 'inviteRow', lay)
      ctx.btn('roomInAccept' .. i, M.ID.INVITE_ACCEPT(it.id), LAY.inBtnX[1], y,
        LAY.inBtnW[1], 36, S.copy('room.invites.accept') or '现在加入',
        { primary = true, font = M.FONT.pill, padX = 2, padY = 2 })
      ctx.btn('roomInLater' .. i, M.ID.INVITE_LATER(it.id), LAY.inBtnX[2], y,
        LAY.inBtnW[2], 36, S.copy('room.invites.later') or '本局后加入',
        { font = M.FONT.pill, padX = 2, padY = 2 })
      ctx.btn('roomInDecline' .. i, M.ID.INVITE_DECLINE(it.id), LAY.inBtnX[3], y,
        LAY.inBtnW[3], 36, S.copy('room.invites.decline') or '拒绝',
        { base = COL.softGray, font = M.FONT.pill, padX = 2, padY = 2 })
    end
    ctx.label('roomOutTitle', -360, LAY.outTitleY, 260, S.copy('room.invites.outTitle') or '我发出的邀请',
      M.FONT.section, COL.ink, 'section', 'outTitle', 'Left')
    local outgoing = inv.outgoing or {}
    if #outgoing == 0 then
      ctx.label('roomOutNone', 0, LAY.outRowY, 860, S.copy('room.invites.noneOut') or '暂无发出的邀请',
        M.FONT.row, COL.dim, 'row', 'outNone')
    end
    for i = 1, math.min(3, #outgoing) do
      local it = outgoing[i]
      local y = LAY.outRowY - (i - 1) * LAY.outStep
      local lay = 'out' .. i
      ctx.pill('roomOutBg' .. i, 0, y, LAY.inRowW, LAY.outRowH, COL.softGray,
        M.LAYER.card, 'inviteRow', lay)
      local txt = string.format(S.copy('room.invites.outFmt') or '已邀请 %s（%s · %d 人）· 等待回应',
        it.targetName or '—', it.kindName or '对局', it.nPlayers or 0)
      local ttlTxt = (it.ttl and it.ttl > 0)
        and string.format(S.copy('room.invites.ttlFmt') or '剩 %d 秒', it.ttl) or ''
      ctx.label('roomOutTxt' .. i, LAY.outTextX, y, LAY.outTextW, txt .. ' · ' .. ttlTxt,
        M.FONT.row, COL.ink, 'inviteRow', lay)
      ctx.btn('roomOutCancel' .. i, M.ID.INVITE_CANCEL(it.id), LAY.outCancelX, y,
        LAY.outCancelW, 32, S.copy('room.invites.cancel') or '取消邀请',
        { base = COL.softRed, accent = COL.red, font = M.FONT.pill, padX = 2, padY = 2 })
    end
    -- 发起邀请：三个组合按钮（无场时全房/上局会自动先开合作组队；已发出的类别禁用）
    local cx = { -220, 0, 220 }
    local hasMatch = m.match ~= nil
    local hasLast = m.lastTeamCount and m.lastTeamCount > 0
    local hasSpec = false
    for _, mem in ipairs(m.members or {}) do
      if mem.activity == 3 and not mem.isMe then hasSpec = true end
    end
    ctx.btn('roomInvAll', M.ID.INVITE_ALL, cx[1], LAY.ctxY, 190, 42,
      S.copy('room.invites.all') or '邀请全房',
      { primary = true, accent = COL.goldDeep, enabled = not m.invitedAll })
    ctx.btn('roomInvLast', M.ID.INVITE_LAST, cx[2], LAY.ctxY, 190, 42,
      S.copy('room.invites.last') or '邀请上局队友',
      { accent = COL.blue, enabled = hasLast and not m.invitedLast, font = M.FONT.pill })
    ctx.btn('roomInvSpec', M.ID.INVITE_SPEC, cx[3], LAY.ctxY, 190, 42,
      S.copy('room.invites.spec') or '邀请观战者',
      { accent = COL.cyan, enabled = hasMatch and hasSpec and not m.invitedSpec, font = M.FONT.pill })
    ctx.noticeLine(m.notice and m.notice.text or '', LAY.noticeY)
    ctx.foot(S.copy('room.invites.hint') or '')
  end

  -- ===== ③ spectate =====
  local function spectateScreen(ctx)
    local m = ctx.model
    local LAY = M.LAY
    local match = m.match
    if not match then
      ctx.label('roomSpecNone', 0, 40, 800, S.copy('room.spectate.noMatch') or '当前没有可观看的对局',
        M.FONT.section, COL.dim, 'section', 'specNone')
      ctx.noticeLine(m.notice and m.notice.text or '', LAY.noticeY)
      ctx.foot(S.copy('room.spectate.hint') or '')
      return
    end
    local sum = string.format(S.copy('room.spectate.summaryFmt') or '%s · %d 人 · %s · 房主 P%d',
      ctx.modeShort(match.mode), #match.players, ctx.stageName(match.stage), match.host)
    ctx.label('roomSpecSum', 0, LAY.specSumY, 860, sum, M.FONT.row + 2, COL.ink, 'summary', 'specSum')
    local focus = tonumber(m.focus) or 0
    -- 全场按钮
    local allOn = focus == 0
    ctx.btn('roomSpecAll', M.ID.SPEC_FOCUS(0), LAY.focusAllX, LAY.focusAllY, LAY.focusAllW,
      LAY.focusAllH, S.copy('room.spectate.focusAll') or '全场',
      { base = allOn and COL.softGold or COL.paper, primary = false, accent = COL.goldDeep,
        font = M.FONT.pill })
    if allOn then
      -- 选中的全场胶囊加一圈更深的描边色块（不画方框：用胶囊底强调）
      ctx.pill('roomSpecAllSel', LAY.focusAllX, LAY.focusAllY - 24, LAY.focusAllW - 40, 4,
        COL.goldDeep, M.LAYER.card, 'focusSel', 'focusAll')
    end
    local groups = match.groups or {}
    for gi = 1, math.min(4, #groups) do
      local g = groups[gi]
      local col = (gi - 1) % 2
      local row = math.floor((gi - 1) / 2)
      local x = LAY.groupX[col + 1]
      local y = LAY.groupY[row + 1]
      local lay = 'grp' .. gi
      local accent = (g.team == 2) and COL.red or (match.mode == 1 and COL.blue or COL.green)
      local on = focus == gi
      local bg = on and M.mix(COL.paper, accent, 0.20) or COL.paper
      ctx.pill('roomGrpBg' .. gi, x, y, LAY.groupW, LAY.groupH, bg, M.LAYER.card, 'groupCard', lay)
      local gtxt
      if g.mode == 'pair' then
        gtxt = string.format(S.copy('room.spectate.groupFmt') or '队伍%d · 组%d', g.team, gi)
      else
        gtxt = string.format(S.copy('room.spectate.groupSoloFmt') or '队伍%d · 单人全控', g.team)
      end
      ctx.label('roomGrpTitle' .. gi, x, y + LAY.groupNameY, LAY.groupW - 24, gtxt,
        M.FONT.section, COL.ink, 'groupCard', lay)
      for pi = 1, #g.players do
        local pid = g.players[pi]
        local role = g.roles[pid] or 'solo'
        local line = string.format('%s %s', ctx.roleName(role), ctx.playerLabel(pid, match.names))
        local ly = y + (LAY.groupLineY[pi] or -46)
        ctx.label('roomGrpLine' .. gi .. '_' .. pi, x - 20, ly, LAY.groupW - 60, line,
          M.FONT.row, COL.sub, 'groupCard', lay)
      end
      ctx.addHit('roomGrpHit' .. gi, M.ID.SPEC_FOCUS(gi), x, y, LAY.groupW, LAY.groupH,
        true, accent, 2, 2)
    end
    -- 申请下一局 + 信息
    local mineNext = match.nextRound and match.nextRound.mine
    local nextLabel = mineNext and (S.copy('room.spectate.nextBtnOn') or '已申请下一局')
      or (S.copy('room.spectate.nextBtnOff') or '申请下一局')
    ctx.btn('roomSpecNext', M.ID.SPEC_NEXT, 360, LAY.focusAllY, 150, 38, nextLabel,
      { base = mineNext and COL.softGreen or COL.paper, accent = COL.green,
        enabled = m.isSpectator == true, font = M.FONT.pill })
    local nextNames = match.nextRound and match.nextRound.names or {}
    local info = (#nextNames > 0)
      and string.format(S.copy('room.spectate.nextInfoFmt') or '申请下一局：%s',
        table.concat(nextNames, '、'))
      or (S.copy('room.spectate.nextNone') or '暂无观战者申请下一局')
    ctx.label('roomSpecNextInfo', LAY.nextInfoX - 120, LAY.focusAllY, 400, info,
      M.FONT.badge, COL.dim, 'summary', 'nextInfo')
    -- 底部上下文
    local cx = { -220, 0, 220 }
    if m.isSpectator then
      if match.stage == 'VOTE' then
        ctx.btn('roomCtxSpecEnter', M.ID.MATCH_JOIN, cx[1], LAY.ctxY, 190, 42,
          m.joining and '正在加入…' or '改为参赛', { primary = true, enabled = not m.joining })
      else
        ctx.btn('roomCtxSpecEnter', M.ID.MATCH_ENTER, cx[1], LAY.ctxY, 190, 42,
          S.copy('room.match.back') or '返回观战', { primary = true })
      end
      ctx.btn('roomCtxSpecExit', M.ID.SPEC_EXIT, cx[2], LAY.ctxY, 190, 42,
        S.copy('room.match.exitSpec') or '退出观战', { base = COL.softGray, accent = COL.gray,
          enabled = not m.joining })
    elseif m.match and m.match.isPlayer then
      ctx.btn('roomCtxSpecEnter', M.ID.MATCH_ENTER, cx[1], LAY.ctxY, 190, 42,
        S.copy('room.match.enter') or '进入对局', { primary = true })
    else
      ctx.btn('roomCtxSpecEnter', M.ID.SPEC_ENTER, cx[1], LAY.ctxY, 190, 42,
        S.copy('room.spectate.enter') or '进入观战', { primary = true, accent = COL.cyan })
    end
    ctx.noticeLine(m.notice and m.notice.text or '', LAY.noticeY)
    ctx.foot(S.copy('room.spectate.hint') or '')
  end

  -- ===== ④ team（组队投票分工）=====
  local function teamScreen(ctx)
    local m = ctx.model
    local LAY = M.LAY
    local match = m.match
    if not match then return end
    local votes = match.votes or { coop = 0, pvp = 0 }
    local myPick = m.myPick or {}
    local myMode = myPick.modeVote
    local modes = {
      { mode = 0, name = S.copy('room.mode.coop') or '合作 vs AI',
        desc1 = S.copy('room.mode.coopDesc1') or '共守一盘 · 每 2 人一组',
        desc2 = S.copy('room.mode.coopDesc2') or '第1行动手 · 第2旋转手 · 奇数尾全控',
        votes = votes.coop or 0,
        accent = COL.green, base = COL.softGreen },
      { mode = 1, name = S.copy('room.mode.pvp') or '分组对抗',
        desc1 = S.copy('room.mode.pvpDesc1') or '双方各一盘 · 前半队1 后半队2',
        desc2 = S.copy('room.mode.pvpDesc2') or '1v1 各自全控 · 其余每 2 人一组',
        votes = votes.pvp or 0,
        accent = COL.red, base = COL.softRed },
    }
    for i = 1, 2 do
      local md = modes[i]
      local x = LAY.modeX[i]
      local id = M.ID.PICK_MODE(md.mode)
      local on = (myMode == md.mode)
      local st = ctx.stateOf(id, true)
      local bg = on and M.mix(md.base, md.accent, 0.22) or md.base
      if st == M.STATE.HOVER then bg = M.mix(bg, md.accent, 0.18)
      elseif st == M.STATE.PRESS then bg = M.mix(bg, COL.ink, 0.12) end
      local lay = 'mode' .. i
      ctx.pill('roomModeBg' .. i, x, LAY.modeY, LAY.modeW, LAY.modeH, bg, M.LAYER.card,
        'modeCard', lay)
      ctx.label('roomModeName' .. i, x, LAY.modeY + LAY.modeNameY, LAY.modeW - 40, md.name,
        M.FONT.modeName, COL.ink, 'modeCard', lay)
      -- 两行说明：短句各自控宽，PC 21:9/16:9 与手机都不裁字（原单行 roomModeDesc1 fits=false）
      ctx.label('roomModeDesc' .. i, x, LAY.modeY + LAY.modeDescY, LAY.modeW - 24, md.desc1,
        M.FONT.cardDesc, COL.sub, 'modeCard', lay)
      ctx.label('roomModeDesc' .. i .. 'B', x, LAY.modeY + LAY.modeDesc2Y, LAY.modeW - 24, md.desc2,
        M.FONT.cardDesc, COL.sub, 'modeCard', lay)
      local vt = string.format(S.copy('room.team.votesFmt') or '%d 票', md.votes)
      ctx.label('roomModeVotes' .. i, x - 70, LAY.modeY + LAY.modeVotesY, 140, vt,
        M.FONT.modeName - 4, on and COL.ink or COL.sub, 'modeCard', lay)
      if on then
        ctx.label('roomModeMine' .. i, x + 84, LAY.modeY + LAY.modeVotesY, 140,
          S.copy('room.team.mine') or '你的选择', M.FONT.badge, COL.goldDeep, 'modeCard', lay)
      end
      ctx.addHit('roomModeHit' .. i, id, x, LAY.modeY, LAY.modeW, LAY.modeH, true,
        md.accent, 2, 2)
    end
    -- VOTE 中 mode 只是发起模式，START 才按票定稿。先收偏好，最终为合作时不分队。
    local teamOpts = {
      { 0, S.copy('room.team.auto') or '自动' },
      { 1, S.copy('room.team.team1') or '队1' },
      { 2, S.copy('room.team.team2') or '队2' },
    }
    local myTeam = tonumber(myPick.teamPref) or 0
    ctx.label('roomPickTeamLbl', LAY.pickLabelX, LAY.pickTeamY, LAY.pickLabelW,
      S.copy('room.team.pickTeam') or '分队偏好', M.FONT.row, COL.sub, 'pick', 'pickTeamLbl')
    for i = 1, 3 do
      local opt = teamOpts[i]
      local on = (myTeam == opt[1])
      local id = M.ID.PICK_TEAM(opt[1])
      ctx.btn('roomPickTeam' .. i, id, LAY.pickX[i], LAY.pickTeamY, LAY.pickW, LAY.pickH,
        opt[2], { base = on and COL.softGold or COL.paper, accent = COL.goldDeep,
          font = M.FONT.pill, enabled = match.isPlayer == true })
    end
    -- 分工偏好
    local roleOpts = {
      { 0, S.copy('room.team.roleAuto') or '自动' },
      { 1, S.copy('room.team.roleAct') or '行动手' },
      { 2, S.copy('room.team.roleRot') or '旋转手' },
    }
    local myRole = tonumber(myPick.rolePref) or 0
    ctx.label('roomPickRoleLbl', LAY.pickLabelX, LAY.pickRoleY, LAY.pickLabelW,
      S.copy('room.team.pickRole') or '分工偏好', M.FONT.row, COL.sub, 'pick', 'pickRoleLbl')
    for i = 1, 3 do
      local opt = roleOpts[i]
      local on = (myRole == opt[1])
      local id = M.ID.PICK_ROLE(opt[1])
      ctx.btn('roomPickRole' .. i, id, LAY.pickX[i], LAY.pickRoleY, LAY.pickW, LAY.pickH,
        opt[2], { base = on and COL.softGold or COL.paper, accent = COL.goldDeep,
          font = M.FONT.pill, enabled = match.isPlayer == true })
    end
    -- 座次预览（服务端 players/groups 权威；按组逐行，4 组各占一行不重叠）
    ctx.label('roomPreviewTitle', LAY.previewX, LAY.previewTitleY, LAY.previewW,
      S.copy('room.team.previewTitle') or '当前座次预览（服务端权威）', M.FONT.row, COL.ink,
      'preview', 'previewTitle')
    local groups = match.groups or {}
    for gi = 1, math.min(4, #groups) do
      local g = groups[gi]
      local y = LAY.previewY[gi] or LAY.previewY[4]
      local teamName = (g.team == 2) and (S.copy('room.spectate.team2') or '队伍2')
        or (S.copy('room.spectate.team1') or '队伍1')
      local line
      if g.mode == 'pair' then
        local a, b = g.players[1], g.players[2]
        line = string.format('组%d %s：%s / %s', gi, teamName,
          ctx.playerLabel(a, match.names), ctx.playerLabel(b, match.names))
      else
        local a = g.players[1]
        line = string.format('组%d %s：%s（%s）', gi, teamName,
          ctx.playerLabel(a, match.names), S.copy('room.spectate.roleSolo') or '全控')
      end
      ctx.label('roomPreview' .. gi, LAY.previewX, y, LAY.previewW, line,
        M.FONT.mini, COL.sub, 'preview', 'preview' .. gi)
    end
    -- 邀请、分工和开局放在同一屏，不让队员误以为需要自己启动。
    local cx = { -330, -114, 112, 330 }
    local isHost = (m.self == match.host)
    local canInvite = false
    for _, mem in ipairs(m.members or {}) do
      if mem.invitable and not (m.invitedSet or {})[mem.id] then canInvite = true break end
    end
    ctx.btn('roomCtxLeave', isHost and M.ID.LEAVE or M.ID.SWITCH_WATCH, cx[1], LAY.ctxY, 190, 42,
      isHost and '退出组队' or '改为观战', { base = COL.softGray, accent = COL.gray })
    ctx.btn('roomCtxInvAll', M.ID.INVITE_ALL, cx[2], LAY.ctxY, 206, 42,
      canInvite and (m.invitedAll and '已邀请 · 等待回应' or '邀请其他队友')
        or (#match.players < 2 and '等待队友加入' or '队友已在场'),
      { base = COL.softGold, primary = #match.players < 2, enabled = canInvite and not m.invitedAll })
    local endless = match.matchSeconds == 0
    local pace = endless and '死斗' or '限时 4 分钟'
    ctx.btn('roomCtxPace', M.ID.PACE, cx[3], LAY.ctxY, 202, 42,
      isHost and (pace .. ' · 切换') or ('房主选定 · ' .. pace),
      { base = endless and COL.softGreen or COL.paper, accent = COL.green, enabled = isHost, font = M.FONT.row })
    ctx.btn('roomCtxStart', M.ID.START, cx[4], LAY.ctxY, 190, 42,
      isHost and S.copy('room.team.hostBtn') or S.copy('room.team.notHost'),
      { primary = true, enabled = isHost and #match.players >= 2 })
    local notice = m.notice and m.notice.text or ''
    if notice == '' and isHost and #match.players < 2 then
      notice = m.invitedAll and '邀请已发出 · 可最小化等待，或在「邀请」查看回应'
        or (canInvite and '还差一位队友 · 点「邀请其他队友」，或在房间页点名邀请' or '至少需要两人 · 等待队友加入后再开始')
    end
    if notice == '' then notice = isHost and (S.copy('room.team.hostHint') or '')
      or (S.copy('room.team.guestHint') or '') end
    ctx.noticeLine(notice, LAY.noticeY)
    ctx.foot(S.copy('room.team.hint') or '')
  end

  -- ===== ⑤ ready（准备闸）=====
  local function readyScreen(ctx)
    local m = ctx.model
    local LAY = M.LAY
    local match = m.match
    if not match then return end
    local left = math.max(0, math.floor(tonumber(m.left) or 0))
    local total = tonumber(m.leftTotal) or 60
    local low = left <= 10
    local countColor = low and COL.red or COL.ink
    local lay = 'count'
    ctx.pill('roomCountBg', 0, LAY.countY, LAY.countW, LAY.countH,
      low and COL.softRed or COL.softGold, M.LAYER.card, 'count', lay)
    ctx.label('roomCount', 0, LAY.countY, 260, string.format('%d', left),
      low and M.FONT.count + 8 or M.FONT.count, countColor, 'count', lay)
    ctx.label('roomCountUnit', 150, LAY.countY - 6, 150,
      string.format('/ %d 秒', total), M.FONT.countUnit, low and COL.red or COL.sub,
      'count', lay)
    local readyCount = match.readyCount or 0
    local need = #match.players
    ctx.label('roomCountTitle', -270, LAY.countY, 180,
      S.copy('room.ready.countTitle') or '准备倒计时', M.FONT.row, COL.sub, 'count', lay)
    -- 进度胶囊
    ctx.pill('roomProgBg', 0, LAY.progY, LAY.progW, LAY.progH,
      readyCount >= need and COL.softGreen or COL.softGold, M.LAYER.card, 'progress', 'prog')
    ctx.pill('roomProgFill', 0, LAY.progY, math.max(12, LAY.progW * readyCount / math.max(1, need)),
      LAY.progH, readyCount >= need and COL.green or COL.goldDeep, M.LAYER.card, 'progress', 'prog')
    ctx.label('roomProgTxt', 0, LAY.progY, LAY.progW,
      string.format(S.copy('room.ready.readyFmt') or '已准备 %d/%d', readyCount, need),
      M.FONT.row + 2, COL.ink, 'progress', 'prog')
    -- 两列：已准备 / 还在等待
    local cols = {
      { list = match.readyList or {}, head = S.copy('room.ready.readyHead') or '已准备名单',
        empty = S.copy('room.ready.emptyReady') or '还没有人准备好', mark = S.copy('room.ready.readyMark') or '已准备',
        color = COL.green, bg = COL.softGreen },
      { list = match.waiting or {}, head = S.copy('room.ready.waitHead') or '还在等待',
        empty = S.copy('room.ready.allReady') or '全员已准备 · 即将开始', mark = S.copy('room.ready.waitMark') or '未准备',
        color = COL.orange, bg = COL.softGold },
    }
    for ci = 1, 2 do
      local col = cols[ci]
      local x = LAY.readyColX[ci]
      ctx.pill('roomReadyHeadBg' .. ci, x, LAY.readyHeadY, LAY.readyColW, LAY.readyHeadH,
        COL.softGray, M.LAYER.card, 'readyHead', 'readyHead' .. ci)
      ctx.label('roomReadyHead' .. ci, x, LAY.readyHeadY, LAY.readyColW - 20, col.head,
        M.FONT.section, COL.ink, 'readyHead', 'readyHead' .. ci)
      if #col.list == 0 then
        ctx.label('roomReadyEmpty' .. ci, x, LAY.readyRowY, LAY.readyColW, col.empty,
          M.FONT.badge, COL.dim, 'readyRow', 'readyEmpty' .. ci)
      end
      for ri = 1, math.min(8, #col.list) do
        local e = col.list[ri]
        local y = LAY.readyRowY - (ri - 1) * LAY.readyStep
        local lay2 = 'rd' .. ci .. '_' .. ri
        ctx.pill('roomReadyRowBg' .. ci .. '_' .. ri, x, y, LAY.readyColW, LAY.readyRowH,
          e.isMe and COL.softGold or col.bg, M.LAYER.card, 'readyRow', lay2)
        local roleTxt = ctx.roleName(e.role)
        ctx.label('roomReadyRowTxt' .. ci .. '_' .. ri, x - 30, y, 300,
          string.format('%s · %s', ctx.playerLabel(e.id, match.names), roleTxt), M.FONT.row, COL.ink,
          'readyRow', lay2)
        ctx.label('roomReadyRowMark' .. ci .. '_' .. ri, x + 170, y, 56, col.mark,
          M.FONT.badge, col.color, 'readyRow', lay2)
      end
    end
    -- 等待信息：右列已经逐人展示；leader/教学屏可从 model.match.readyList/waiting 或 readyInfo() 取同一份数据
    -- 底部上下文
    local cx = { -220, 0, 220 }
    local isPlayer = match.isPlayer == true
    if isPlayer then
      local ready = match.ready[m.self] == true
      local pending = m.readyPending == true
      local label = pending and (S.copy('room.ready.btnPending') or '等待服务器确认…')
        or (ready and (S.copy('room.ready.btnCancel') or '取消准备')
          or (S.copy('room.ready.btnReady') or '我准备好了'))
      ctx.btn('roomCtxReady', M.ID.READY_TOGGLE, cx[3], LAY.ctxY, 190, 42, label,
        { primary = not ready, base = ready and COL.softGreen or COL.paper,
          accent = ready and COL.green or COL.goldDeep, enabled = not pending,
          font = M.FONT.pill, arrow = not ready })
      ctx.btn('roomCtxLeave', M.ID.LEAVE, cx[1], LAY.ctxY, 190, 42,
        S.copy('room.ready.leaveVote') or '回大厅投票', { base = COL.softGray, accent = COL.gray })
    else
      ctx.label('roomSpecReady', 0, LAY.ctxY, 700,
        S.copy('room.ready.spectator') or '观战中 · 准备由本局玩家确认',
        M.FONT.row, COL.sub, 'summary', 'specReady')
      if m.isSpectator then
        ctx.btn('roomCtxSpecExit', M.ID.SPEC_EXIT, cx[3], LAY.ctxY, 190, 42,
          S.copy('room.match.exitSpec') or '退出观战', { base = COL.softGray, accent = COL.gray })
      end
    end
    local notice = m.notice and m.notice.text or ''
    if notice == '' and left <= 10 then notice = S.copy('room.ready.timeoutSoon') or '' end
    ctx.noticeLine(notice, LAY.noticeY)
    ctx.foot(S.copy('room.ready.hint') or '')
  end

  -- ===== ⑥ settle（结算回厅/重开）=====
  local function settleScreen(ctx)
    local m = ctx.model
    local LAY = M.LAY
    local match = m.match
    if not match then return end
    local res = m.result
    local isPlayer = match.isPlayer == true
    local names = match.names or {}
    local team1Name = S.copy('room.settle.team1') or '队伍1'
    local team2Name = S.copy('room.settle.team2') or '队伍2'
    local sumTxt = string.format(S.copy('room.settle.summaryFmt') or '第 %d 轮 · %s · 本局 %d 人',
      match.round or 1, ctx.modeShort(match.mode), #match.players)
    ctx.label('roomSettleSum', 0, res and LAY.settleSumYResult or LAY.settleSumY, 860,
      sumTxt, M.FONT.section, COL.ink, 'summary', 'settleSum')

    -- ===== 结算结果卡：实际胜负 + 双方分数/消行/结束方式（主控注入 result 后显示）=====
    if res then
      local coop = (match.mode == 0)
      local t1 = coop and (S.copy('room.settle.side') or '我方') or team1Name
      local t2 = coop and (S.copy('room.settle.ai') or 'AI') or team2Name
      local win = (res.winner == 1 or res.winner == 2) and not res.draw
      local title, titleColor
      if not win then
        title = S.copy('room.settle.draw') or '平局'
        titleColor = COL.ink
      elseif coop then
        if res.winner == 1 then
          title = S.copy('room.settle.coopWin') or '合作成功！'
          titleColor = COL.goldDeep
        else
          title = S.copy('room.settle.coopLose') or '挑战失败 · AI 获胜'
          titleColor = COL.ink
        end
      else
        local wname = (res.winner == 1) and team1Name or team2Name
        title = string.format(S.copy('room.settle.pvpWinFmt') or '%s 获胜！', wname)
        titleColor = COL.goldDeep
      end
      local s1 = (res.scores and res.scores[1]) or 0
      local s2 = (res.scores and res.scores[2]) or 0
      local l1 = (res.lines and res.lines[1]) or 0
      local l2 = (res.lines and res.lines[2]) or 0
      local scoreTxt = string.format(S.copy('room.settle.resScoreFmt') or '%s %d 分 · %s %d 分',
        t1, s1, t2, s2)
      local reasonTxt
      if res.reason and res.reason ~= '' then
        reasonTxt = S.copy('room.settle.reason.' .. res.reason) or res.reason
      else
        reasonTxt = S.copy('room.settle.resNoReason') or '—'
      end
      local detail = string.format(S.copy('room.settle.resDetailFmt') or '消行 %d / %d · 结束方式：%s',
        l1, l2, reasonTxt)
      local rbg = (not win) and COL.softGray or ((res.winner == 1) and COL.softGreen or COL.softRed)
      local ry = LAY.resultY
      ctx.pill('roomResultBg', 0, ry, LAY.resultW, LAY.resultH, rbg, M.LAYER.card, 'result', 'result')
      ctx.label('roomResultTitle', LAY.resultTitleX, ry + 12, LAY.resultTitleW, title,
        M.FONT.cardTitle, titleColor, 'result', 'result')
      ctx.label('roomResultScore', LAY.resultScoreX, ry + 12, LAY.resultScoreW, scoreTxt,
        M.FONT.row + 2, COL.ink, 'result', 'result')
      ctx.label('roomResultDetail', 0, ry + LAY.resultDetailDY, LAY.resultDetailW, detail,
        M.FONT.badge, COL.sub, 'result', 'result')
    end

    local cardH = res and LAY.voteCardHResult or LAY.voteCardH
    local cardY = res and LAY.voteCardYResult or LAY.voteCardY
    local cards = {
      { key = 'restart', info = match.restart or { count = 0, need = #match.players, list = {}, remaining = match.players },
        title = S.copy('room.settle.restartTitle') or '同局重开',
        desc = S.copy('room.settle.restartDesc') or '',
        btnAgree = S.copy('room.settle.restartBtn') or '同意重开',
        accent = COL.green, base = COL.softGreen, hit = M.ID.VOTE_RESTART,
        passedText = S.copy('room.settle.passedRestart') or '全员同意 · 将进入下一轮' },
      { key = 'back', info = match.back or { count = 0, need = math.floor(#match.players / 2) + 1, list = {}, remaining = match.players },
        title = S.copy('room.settle.backTitle') or '回大厅',
        desc = S.copy('room.settle.backDesc') or '',
        btnAgree = S.copy('room.settle.backBtn') or '同意回厅',
        accent = COL.blue, base = COL.softBlue, hit = M.ID.VOTE_BACK,
        passedText = S.copy('room.settle.passedBack') or '已超过半数 · 将回大厅',
        needLabel = '超过半数' },
    }
    for i = 1, 2 do
      local cd = cards[i]
      local y = cardY[i]
      local info = cd.info
      local lay = 'vote.' .. cd.key
      ctx.pill('roomVoteBg' .. i, 0, y, LAY.voteCardW, cardH, cd.base,
        M.LAYER.card, 'voteCard', lay)
      ctx.label('roomVoteTitle' .. i, LAY.voteTitleX, y + 24, LAY.voteTitleW, cd.title,
        M.FONT.cardTitle, COL.ink, 'voteCard', lay)
      ctx.label('roomVoteDesc' .. i, LAY.voteTitleX, y - 2, LAY.voteTitleW, cd.desc,
        M.FONT.badge, COL.sub, 'voteCard', lay)
      local need = info.need or #match.players
      local count = info.count or 0
      local passed = count >= need
      local agreeTxt = string.format(S.copy('room.settle.agreeFmt') or '已同意 %d/%d',
        count, need)
      local listTxt
      if count == 0 then listTxt = S.copy('room.settle.noneAgree') or '还没有人同意'
      else listTxt = string.format(S.copy('room.settle.agreeListFmt') or '已同意：%s',
        ctx.namesJoin(info.list or {}, names)) end
      local rem = info.remaining or {}
      local remTxt = ''
      if passed then
        remTxt = cd.passedText or (S.copy('room.settle.allAgree') or '全员同意')
      else
        remTxt = string.format(S.copy('room.settle.remainFmt') or '未同意：%s',
          ctx.namesJoin(rem, names))
      end
      ctx.label('roomVoteProg' .. i, LAY.voteTextX, y + 24, 280, agreeTxt, M.FONT.row + 2,
        passed and cd.accent or COL.ink, 'voteCard', lay)
      ctx.label('roomVoteAgree' .. i, LAY.voteTextX, y - 2, LAY.voteTextW, listTxt, M.FONT.mini,
        COL.sub, 'voteCard', lay)
      ctx.label('roomVoteRemain' .. i, LAY.voteTextX, y - 26, LAY.voteTextW, remTxt, M.FONT.mini,
        COL.dim, 'voteCard', lay)
      local mine = info.mine == true
      local btnLabel = mine and (S.copy('room.settle.btnCancel') or '取消同意') or cd.btnAgree
      ctx.btn('roomVoteBtn' .. i, cd.hit, LAY.voteBtnX, y - 6, LAY.voteBtnW, LAY.voteBtnH,
        btnLabel, { base = mine and COL.softGold or COL.paper,
          primary = (not mine) and cd.key == 'restart', accent = cd.accent,
          enabled = isPlayer, font = M.FONT.pill })
    end
    -- 观战/待加入信息
    local extra = {}
    local nr = match.nextRound and match.nextRound.names or {}
    extra[#extra + 1] = (#nr > 0)
      and string.format(S.copy('room.settle.spectateFmt') or '观战者申请下一局：%s', table.concat(nr, '、'))
      or (S.copy('room.settle.spectateNone') or '暂无观战者申请下一局')
    local pj = match.pendingJoin and match.pendingJoin.names or {}
    if #pj > 0 then
      extra[#extra + 1] = string.format(S.copy('room.settle.pendingFmt') or '本局结束后加入：%s',
        table.concat(pj, '、'))
    end
    ctx.label('roomSettleExtra', 0, LAY.settleHintY - 26, 880, table.concat(extra, ' ｜ '),
      M.FONT.badge, COL.sub, 'summary', 'settleExtra')
    ctx.label('roomSettleHint', 0, LAY.settleHintY, 880, S.copy('room.settle.hint') or '',
      M.FONT.badge, COL.dim, 'hint', 'settleHint')
    ctx.noticeLine(m.notice and m.notice.text or '', LAY.noticeY)
    ctx.foot(S.copy('room.settle.hintleave') or '等待全员表决…')
  end

  -- ===== ⑦ 屏幕入口 =====
  S.screen = function(model, o)
    o = o or {}
    model = model or {}
    local screen = model.screen or 'home'
    local ctx = makeCtx(model, o)
    if screen ~= 'home' and screen ~= 'invites' and screen ~= 'spectate'
      and screen ~= 'team' and screen ~= 'ready' and screen ~= 'settle' then
      return {}, {}
    end
    ctx.cardFrame(screen, screen, screen)
    if screen == 'home' then homeScreen(ctx)
    elseif screen == 'invites' then invitesScreen(ctx)
    elseif screen == 'spectate' then spectateScreen(ctx)
    elseif screen == 'team' then teamScreen(ctx)
    elseif screen == 'ready' then readyScreen(ctx)
    elseif screen == 'settle' then settleScreen(ctx) end
    -- 热区（tpl='hit'，层 touch，最后创建）
    local CUR_KINDS = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
    for i = 1, #ctx.hits do
      local h = ctx.hits[i]
      local on, cursor = {}, {}
      if o.onHover then
        on.CursorEnter = function() o.onHover(h.id, true) end
        on.CursorExit = function() o.onHover(h.id, false) end
      end
      if o.onPress then
        on.CursorDown = function() o.onPress(h.id, true) end
        on.CursorUp = function() o.onPress(h.id, false) end
      end
      if o.onActivate and h.enabled and not model.leaving then
        on.CursorClick = function() o.onActivate(h.id) end
      end
      for k = 1, #CUR_KINDS do
        if on[CUR_KINDS[k]] then cursor[#cursor + 1] = CUR_KINDS[k] end
      end
      ctx.out[#ctx.out + 1] = {
        key = 'roomHit.' .. h.id, name = 'roomHit.' .. h.key, role = 'hit',
        layer = M.LAYER.hit, tpl = 'hit',
        pos = { h.x, h.y }, size = { h.w, h.h },
        hitId = h.id, action = h.action, hitEnabled = h.enabled,
        container = true, layout = 'hit.' .. h.id, layoutGroup = h.key,
        cursor = cursor, on = on,
      }
    end
    if o.window then
      -- 左侧留出真实演示盘。说明、形状和命中几何整体平移，不能只挪卡面。
      local shift = M.windowLayout(ctx.W, ctx.H).shift
      for _, n in ipairs(ctx.out) do n.pos[1] = n.pos[1] + shift end
      for _, h in ipairs(ctx.hits) do h.x = h.x + shift end
    end
    return ctx.out, ctx.hits
  end

  -- 短提示与邀请共用独立顶层；始终让出导航，不生成任何热区。
  S.hint = function(text, o)
    local w,h = o.canvas[1],o.canvas[2]
    local k = math.min(2,w/1280,h/720)
    local width,y = math.min(w-32,540*k),h/2-93*k
    local out = pill('sessionHintBg',0,y,width,42*k,COL.ink,M.LAYER.toast,'bar','sessionHint')
    out[#out+1] = label('sessionHint',0,y,width-28*k,text,S.fontOf(16,k,o.device),
      COL.white,M.LAYER.toast,'hint','sessionHint')
    return out
  end

  -- ===== ⑦′ 房间事件顶栏（突出通知）=====
  -- 只在房间内会被漏看的事件发生时，由 scr_session 在独立 toast 层短暂显示（2.4–3.0 秒）。
  -- 纯展示：不建热区、不置换底下的练习/结算；随时可继续原来的操作。
  -- 默认顶部居中，深色胶囊贴屏幕上沿：顶边距屏顶 19k、底边在 49k；16:9 各类画布下都高于房间标题，
  -- 不压标题、不压任何按钮/热区。入场自上方 0.6h 内轻轻落位（起点仍留在屏内），退场原路轻收。
  -- 引导页（single/multi）标题与副标题占满顶栏中央、面板也贴近上沿，改落左上角安全槽
  -- （o.toastSlot='topLeft'）：竖向只占屏顶 7k–37k（引导面板从 44k/84k 起），横向以真实标题节点
  -- 的墨迹左沿为界（o.toastKeepOut），小步落位 lift=6k、起点仍距屏顶 ≥1k。
  local EVENT_IN, EVENT_OUT = 0.20, 0.16
  local EVENT_TONES = {
    gold = COL.gold, cyan = COL.cyan, green = COL.green, orange = COL.orange,
  }
  S.eventToast = function(notice, o)
    o = o or {}
    if not notice or not notice.text or notice.text == '' then return {}, {} end
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or tonumber(o.W) or 1600
    local H = tonumber(cv.H or cv[2]) or tonumber(o.H) or 900
    local device = (o.device == 'mobile') and 'mobile' or 'pc'
    local k = math.min(2, W / 1280, H / 720)
    local f = S.fontOf(15, k, device)
    local topLeft = o.toastSlot == 'topLeft'
    local leftMargin = 8 * k
    local now = tonumber(o.now) or 0
    local at = tonumber(notice.at) or now
    local exp = tonumber(notice.expiresAt) or (at + 2.4)
    local age = now - at
    if age < 0 then age = 0 end
    local dot = math.floor(8 * k + 0.5)
    if dot < 6 then dot = 6 end
    local padL, padR, gap = 16 * k, 16 * k, 8 * k
    local wMax = math.min(W - 20 * k, 640 * k)
    if topLeft then
      local gutter = W * 0.32
      local keep = o.toastKeepOut
      if keep and keep.text and keep.pos then
        local kf = S.fontOf(tonumber(keep.font) or 30, k, device)
        local half = estTextW(keep.text, kf) / 2
        local keepLeft = (tonumber(keep.pos[1]) or 0) - half - 8 * k
        gutter = keepLeft - (-W / 2 + leftMargin)
      end
      if gutter < wMax then wMax = gutter end
      if wMax < 150 * k then wMax = 150 * k end
    end
    local tw = estTextW(notice.text, f)
    -- 实测字宽可能略大于估算：给文字框留一点余量，保证 textLayout.fits 不裁字。
    local slack = math.max(4, math.ceil(f * 0.75 + 1))
    local raw = padL + dot + gap + tw + slack + padR
    if raw > wMax then
      -- 罕见超长文案：先缩字再收紧宽度，保证不越屏。
      local scale = wMax / raw
      if scale < 1 then
        f = math.max(12, math.floor(f * scale))
        tw = estTextW(notice.text, f)
        slack = math.max(4, math.ceil(f * 0.75 + 1))
        raw = padL + dot + gap + tw + slack + padR
      end
    end
    local w = math.max(220 * k, math.min(wMax, raw))
    if w > wMax then w = wMax end
    local h = 30 * k
    -- 入场自上方轻落、停留、退场向上轻收；起点/终点都在屏幕内，时间只由 notice.at / expiresAt 决定。
    local lift = topLeft and (6 * k) or (h * 0.6)
    local dy = 0
    if age < EVENT_IN then
      local p = age / EVENT_IN
      dy = (1 - p) * (1 - p) * (1 - p) * lift
    else
      local remain = exp - now
      if remain < EVENT_OUT then
        local p = 1 - math.max(0, remain) / EVENT_OUT
        dy = p * p * lift
      end
    end
    local y = topLeft and (H / 2 - (7 + 15) * k + dy) or (H / 2 - (19 + 15) * k + dy)
    local tone = EVENT_TONES[notice.tone] or COL.gold
    local pulse = 0.5 + 0.5 * math.sin((age / 1.1) * 2 * math.pi - math.pi / 2)
    local dotColor = M.mix(tone, COL.white, 0.10 + 0.25 * pulse)
    local out = {}
    local x0 = topLeft and (-W / 2 + leftMargin + w / 2) or 0
    local bg = pill('roomEventBg', x0, y, w, h, COL.ink, M.LAYER.toast, 'eventToast', 'eventToast')
    for i = 1, #bg do out[#out + 1] = bg[i] end
    local left = x0 - w / 2 + padL + dot / 2
    out[#out + 1] = shape('roomEventDot', left, y, dot, dot, dotColor, 'circle',
      M.LAYER.toast, 'eventIcon', 'eventToast')
    local tx0 = x0 - w / 2 + padL + dot + gap
    local tx1 = x0 + w / 2 - padR
    out[#out + 1] = label('roomEventTxt', (tx0 + tx1) / 2, y, math.max(10, tw + slack),
      notice.text, f, COL.white, M.LAYER.toast, 'eventText', 'eventToast', 'Left')
    return out, {}
  end

  -- 独立于页内按钮的请求条。占左上模式名槽，不压盘面、倒计时或右上退出键。
  S.voteRequest = function(r, o, answer)
    local k = math.min(o.W / 1280, o.H / 720)
    local x, y = -o.W / 2 + 12*k, o.H / 2 - 39*k
    local nodes = {}
    local function bar(key, cx, w, h, col)
      for _, n in ipairs(pill(key, x+cx*k, y, w*k, h*k, col, M.LAYER.toast, 'vote', key)) do
        nodes[#nodes+1] = n
      end
    end
    local function text(key, cx, dy, w, value, size, color)
      nodes[#nodes+1] = label(key,x+cx*k,y+dy*k,w*k,value,S.fontOf(size,k,o.device),color,
        M.LAYER.toast,'vote',key)
    end
    local who = 'P' .. tostring(r.from)
    if r.name and r.name ~= '' and r.name ~= who then
      local name = r.name:gsub('[%c]', ' ')
      -- 与战术消息一致，给「请求」和 P 号留足空间；不依赖沙箱 utf8 库。
      local cut = 1
      for _ = 1, 4 do
        local b = name:byte(cut)
        if not b then break end
        cut = cut + (b >= 240 and 4 or b >= 224 and 3 or b >= 192 and 2 or 1)
      end
      who = who .. ' ' .. name:sub(1, cut-1) .. (cut <= #name and '…' or '')
    end
    local again = r.field == 'restart'
    bar('voteRibbon', 198, 396, 60, COL.ink)
    text('voteSender',116,11,202,who .. ' 请求',15,COL.white)
    text('voteSubject',116,-11,202,(again and '再来一局' or '一起回大厅') .. '  ' .. r.count .. '/' .. r.need,16,COL.gold)
    local function option(key, cx, width, caption, yes)
      bar(key,cx,width,42,yes and COL.softGreen or COL.softGray)
      text(key .. 'Txt',cx,0,width-4,caption,15,COL.ink)
      nodes[#nodes+1] = { key=key..'Hit', name=key..'Hit', layer=M.LAYER.hit, tpl='hit',
        role='hit', hitId=key, hitEnabled=true, container=true, pos={x+cx*k,y}, size={width*k,50*k},
        cursor={'CursorClick'}, on={CursorClick=function() answer(r,yes) end} }
    end
    option('voteAccept',260,84,r.switch and '改投同意' or '同意',true)
    option('voteLater',346,70,'稍后',false)
    return nodes
  end

  -- ===== ⑧ 单机小通知（非阻挡；main 叠在单机画面顶部）=====
  S.soloNotice = function(model, o)
    o = o or {}
    model = model or {}
    local inv = model.invite
    if not inv then return {}, {} end
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local device = (o.device == 'mobile') and 'mobile' or 'pc'
    local k = math.min(W / M.CARD.BASE_W, H / M.CARD.BASE_H)
    if k < M.CARD.KMIN then k = M.CARD.KMIN elseif k > M.CARD.KMAX then k = M.CARD.KMAX end
    local w = math.min(M.LAY.soloW, (W - 40) / k)
    local h = M.LAY.soloH
    local x, y = 0, H / (2 * k) - M.LAY.soloTopGap - h / 2
    local out, hits = {}, {}
    local function sh(key, sx, sy, sw, shh, color, s, layer, role, layout, container)
      local n = { key = key, name = key, layer = layer or M.LAYER.toast, tpl = 'cell',
        pos = { sx * k, sy * k }, size = { sw * k, shh * k }, color = color,
        role = role, layout = layout }
      if s then n.image = { s = s } end
      if container then n.container = true end
      out[#out + 1] = n
    end
    local function lb(key, sx, sy, sw, str, fontDesign, color, role, layout, align)
      local f = S.fontOf(fontDesign, k, device)
      out[#out + 1] = label(key, sx * k, sy * k, sw * k, str, f, color, M.LAYER.toast,
        role, layout, align)
    end
    local function pill2(key, sx, sy, sw, shh, color, layer, role, layout)
      for _, n in ipairs(pill(key, sx * k, sy * k, sw * k, shh * k, color,
        layer or M.LAYER.toast, role, layout)) do out[#out + 1] = n end
    end
    local stHover, stPress = o.hover, o.press
    local ctxBtnColorLocal
    local function hitBtn(key, id, sx, sy, sw, shh, text, primary, baseColor)
      local st = M.STATE.NORMAL
      if stPress ~= nil and stPress == id then st = M.STATE.PRESS
      elseif stHover ~= nil and stHover == id then st = M.STATE.HOVER end
      local bg = primary and COL.goldDeep or (baseColor or COL.paper)
      if primary then
        if st == M.STATE.HOVER then bg = M.mix(COL.goldDeep, COL.gold, 0.35)
        elseif st == M.STATE.PRESS then bg = M.mix(COL.goldDeep, COL.ink, 0.22) end
      else
        bg = ctxBtnColorLocal(baseColor or COL.paper, st, COL.goldDeep)
      end
      local dy = (st == M.STATE.PRESS) and -M.HIT.PRESS_DY or 0
      pill2(key .. 'Bg', sx, sy + dy, sw, shh, bg, M.LAYER.toast, 'button', 'solo.' .. id)
      lb(key .. 'T', sx, sy + dy, sw - 10, text, M.FONT.pill,
        primary and COL.white or COL.ink, 'button', 'solo.' .. id)
      hits[#hits + 1] = { id = id, action = id, key = key .. 'Hit',
        x = sx * k, y = (sy + dy) * k, w = sw * k + 8 * k, h = shh * k + 8 * k,
        enabled = true, accent = COL.goldDeep }
    end
    ctxBtnColorLocal = function(base, st, accent)
      if st == M.STATE.PRESS then return M.mix(M.mix(base, accent, 0.30), COL.ink, 0.10) end
      if st == M.STATE.HOVER then return M.mix(base, accent, 0.24) end
      return base
    end
    -- 条底
    pill2('soloNoticeBg', x, y, w, h, COL.softGold, M.LAYER.toast, 'bar', 'soloBar')
    -- 文本
    -- 发起者标签：「P3」或「P3 甲」（名字缺省 P<号> 时不再重复成 P3 P3）；kind 用短名（对局/上局队伍/观战）
    local fromPid = tonumber(inv.from or 0) or 0
    local fromFb = 'P' .. tostring(fromPid)
    local fromName = inv.fromName
    local sender = (type(fromName) == 'string' and fromName ~= '' and fromName ~= fromFb)
      and (fromFb .. ' ' .. fromName) or fromFb
    local line = string.format(S.copy('room.solo.noticeFmt') or '%s 邀请你加入%s',
      sender, inv.kindName or '对局')
    if inv.matchSummary and inv.matchSummary ~= '' then
      line = line .. ' · ' .. inv.matchSummary
    end
    lb('soloNoticeTitle', x - w / 2 + 60, y + 12, 140,
      S.copy('room.solo.noticeTitle') or '收到邀请', M.FONT.section, COL.goldDeep,
      'title', 'soloBar')
    lb('soloNoticeTxt', x - w / 2 + 280, y + 12, 320, line, M.FONT.row, COL.ink,
      'desc', 'soloBar')
    lb('soloNoticeHint', x - w / 2 + 280, y - 14, 320,
      model.solo and '立即加入将结束单机 · 也可本局后加入' or '加入后进入多人房间 · 关闭可留在当前页面', M.FONT.mini, COL.dim,
      'hint', 'soloBar')
    -- 按钮：立即加入 / 本局后加入 / 拒绝 / 关闭（「本局后加入」加宽，原 soloLaterT 裁字）
    local bh = 34
    hitBtn('soloAccept', M.ID.INVITE_ACCEPT(inv.id), x + w / 2 - (model.solo and 372 or 306), y - 2, model.solo and 104 or 182, bh,
      S.copy('room.solo.join') or '立即加入', true)
    if model.solo then
      hitBtn('soloLater', M.ID.INVITE_LATER(inv.id), x + w / 2 - 246, y - 2, 118, bh,
        S.copy('room.solo.later') or '本局后加入', false)
    end
    hitBtn('soloDecline', M.ID.INVITE_DECLINE(inv.id), x + w / 2 - 134, y - 2, 74, bh,
      S.copy('room.solo.decline') or '拒绝', false, COL.softGray)
    hitBtn('soloClose', M.ID.INVITE_CLOSE, x + w / 2 - 55, y - 2, 58, bh,
      S.copy('room.solo.close') or '关闭', false, COL.softGray)
    for i = 1, #hits do
      local h = hits[i]
      local on, cursor = {}, {}
      if o.onHover then
        on.CursorEnter = function() o.onHover(h.id, true) end
        on.CursorExit = function() o.onHover(h.id, false) end
      end
      if o.onPress then
        on.CursorDown = function() o.onPress(h.id, true) end
        on.CursorUp = function() o.onPress(h.id, false) end
      end
      if o.onActivate then
        on.CursorClick = function() o.onActivate(h.id) end
      end
      local CUR = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      for kk = 1, #CUR do if on[CUR[kk]] then cursor[#cursor + 1] = CUR[kk] end end
      out[#out + 1] = {
        key = 'roomHit.' .. h.id, name = 'roomHit.' .. h.key, role = 'hit',
        layer = M.LAYER.hit, tpl = 'hit', pos = { h.x, h.y }, size = { h.w, h.h },
        hitId = h.id, action = h.action, hitEnabled = true, container = true,
        layout = 'hit.' .. h.id, cursor = cursor, on = on,
      }
    end
    return out, hits
  end

  S.parseId = M.parseId
  S.ID = M.ID
  S.TEXT = M.TEXT
  S.COPY_KEY = M.COPY_KEY
  -- 红色审计：允许的低时限倒计时文字（roomCount/roomCountUnit）与队伍标识形状（roomTeam*）
  S.isRed = M.isRed
  S.redAudit = function(nodes, allow)
    local bad = {}
    local allowList = allow or { 'roomCount', 'roomCountUnit', 'roomTeam' }
    local function allowed(key)
      for i = 1, #allowList do
        if tostring(key):sub(1, #allowList[i]) == allowList[i] then return true end
      end
      return false
    end
    for i = 1, #(nodes or {}) do
      local n = nodes[i]
      if n.text and n.text ~= '' and n.fcolor ~= nil and M.isRed(n.fcolor)
        and not allowed(n.key) then
        bad[#bad + 1] = { key = n.key, kind = 'text' }
      end
      if n.color ~= nil and M.isRed(n.color) and not allowed(n.key) then
        bad[#bad + 1] = { key = n.key, kind = 'shape' }
      end
    end
    return bad
  end
  S.signature = function(nodes)
    local seen, list = {}, {}
    for i = 1, #(nodes or {}) do
      local k = tostring(nodes[i].key or '')
      local pre = k:match('^(room%u+)') or k
      if not seen[pre] then seen[pre] = true list[#list + 1] = pre end
    end
    table.sort(list)
    return list
  end

  return S
end

return M
