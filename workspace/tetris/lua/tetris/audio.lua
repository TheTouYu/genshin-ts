--[[==========================================================================
tetris/audio.lua —— 音效引擎（id 表 + 同帧帧闸 + 全 pcall）
----------------------------------------------------------------------------
纪律（2026-10-25 定，别改）：
  ① 只在「动作真的发生」时播（移动/旋转成功、锁定、消行、结束），不在每帧播；
  ② 同一帧最多播一条（真机一帧内可能连来两个动作）；force=true 的节点性反馈可破例；
  ③ 全走 pcall —— 真机缺 PlayAudio2D 时一处抛错会中断整段 OnStart（2026-10-24 踩过）。
契约：未挂载模块、只被 require；顶层不碰控件（docs/research/lua-module-contract.md）。
  spec = { game, frameOf = function() -> frameSeq }
=========================================================================]]

local M = {}

local SFX = {
  request = 50946,  -- 切换_轻_展开_02 (0.412s) · 请求（占位：未试听）
  consent = 50915,  -- 确认按钮_重 (0.347s) · 赞成（占位：未试听）
  notice = 50942,   -- 切换_轻_选择_01 (0.404s) · 里程碑（占位：未试听）
  partner = 50897,  -- 按钮点击_轻_标记_02 (0.432s) · 搭档提醒（占位：未试听）
  chat = 50902,     -- 按钮点击_中_卡通_03 (0.285s) · 快捷消息（占位：未试听）
  move   = 50884,   -- 按钮点击_轻_卡通_03 (0.151s)
  rotate = 50883,   -- 按钮点击_轻_卡通_02 (0.151s)
  drop   = 50941,   -- 切换_轻_下降_01
  lock   = 50872,   -- 按钮点击_重_通用_01 (1.024s)
  over   = 50929,   -- 提示性UI_轻_整理背包 (0.978s)
  level  = 40001,   -- 战斗_治疗_回复_01 (1.653s) ← 升级音
  tspin  = 50924,   -- 拍照分享 (1.418s) ← T-spin 专属正反馈（T8）
  -- T7 垃圾行（裁决⑩：波 3 实施时挑；真机人耳确认归 T9 清单⑥）
  garbageSend = 40017,   -- 战斗_远程攻击_投掷_飞刀_01 (1.161s) ← 送出（攻方反馈）
  garbageRecv = 20004,   -- 动物叫声_鬼兜虫_重受击_01 (0.459s) ← 受击（被打方警报）
  -- v3.1 四：鼠标三态音效（用户「给所有悬停变样区加音效」）——50-150ms UI 短音
  hover  = 50870,   -- 按钮点击_轻_卡通_01 (0.084s) ← 悬停进入（最短，连扫防噪）
  -- v5.0 四角色技能（用户 2026-10-29：技能"触发音效/文案/特效一点都没做"）
  -- 选型依据：game-sfx-kit §3.1「节点性反馈 0.5~2s」预算；id 来自官方库 战斗_法阵_<元素>_单次
  skill = { nahida = 40441, keqing = 40391, ganyu = 50017, columbina = 40425 },
  skillFail  = 50931,   -- 提示性UI_轻_失败 (0.285s) ← 技能按不出来（CD/能量/未解锁）的负反馈
  skillReady = 50939,   -- 切换_重_取消隐藏 (0.459s) ← 占位：未试听（换台前/技能转好）
  -- v6.66（用户 2026-12-05「加上满充满的提示音效」）：短促 UI 提示，和开引导同一帧播。
  chargeFull = 50939,   -- 切换_重_取消隐藏 (0.459s)
  press  = 50884,   -- 按钮点击_轻_卡通_03 (0.151s) ← 按下（同 move 音色族）
}
-- 消行按行数换 id：四档互不相同 ⇒ 1 行与 4 行听得出差别（音高关系未确认）
local SFX_CLEAR = { 50917, 40001, 40022, 40054 }   -- 0.785 / 1.653 / 1.064 / 2.000s
local SFX_MUTE = false      -- 调试开关：true 全静音
local sfxFrame = -1         -- 上一次播声的帧号（同一帧最多一条）

-- 引擎状态（本模块私有）：只保留「同帧最多一条」所需的 sfxFrame 与计数。
-- frameSeq 属于 main（按键回调与 OnUpdate 共用同一个帧号），由 spec.frameOf 注入。
local sfxCount = 0          -- 本会话已播条数（探针读数）

M.new = function(spec)
  local game = spec.game
  local frameOf = spec.frameOf or function() return 0 end
  local function noteFail(tag, err) print('audio fail ' .. tag .. ' :: ' .. tostring(err)) end
  local function play(id, force)
    if SFX_MUTE or not id then return false end
    local f = frameOf()
    -- f == 0 表示 OnUpdate 还一次没跑（真机上若不派发就别把音全吞了）⇒ 此时不做帧闸
    if not force and f > 0 and sfxFrame == f then return false end
    sfxFrame = f
    local ok, err = pcall(function() game.PlayAudio2D(id) end)
    if not ok then noteFail('PlayAudio2D', err) return false end
    sfxCount = sfxCount + 1
    return true
  end
  return { play = play, ids = SFX, clear = SFX_CLEAR, count = function() return sfxCount end }
end

-- 音效 id 表对外导出（2026-12-07）：多人表现层（view_fx）只"选哪一条"，id 必须只有这一份。
-- 以前这张表是 file-local，任何新消费方都得抄一遍 id——抄一次漂一次是必然的。
M.SFX = SFX
M.SFX_CLEAR = SFX_CLEAR

return M
