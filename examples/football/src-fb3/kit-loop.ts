// @status: 物理引擎 v3（2026-10-31 重写：固定 15Hz 步长 / 力-冲量管线 / 与渲染解耦）
// fb3/kit-loop.ts —— 20008 造物技能图（1082130436）：**球物理引擎**（客户端算，唯一物理真值源）
//
// ════════════════════════ 设计契约（改代码前必读）════════════════════════
// ① 时间：客户端造物图稳定 15 次/秒 ⇒ 一步 = 1/15 s。`dt` 从**球实体变量 fb_dt** 读
//    （默认 0.0666667，可调）；**不读 Lua 帧时长、不读服务端帧率**——渲染侧有自己的节奏
//    （kit-render 的 fb_dur），两边只通过 kit_state 的 pos/vel/spin 交接，互不引用。
// ② 参数：物理参数首拍从球实体 1077936163（新足球模型，2026-11-02 用户换皮）的
//    自定义变量读入技能变量（S_P_*），
//    缺失/为 0 时用本文件常量兜底（见 G_DEFAULT…）——不会因为变量没配就静默变 0。
//    另有 5 个「活参数」每拍从球实体读，改完下一拍立即生效：
//    fb_dt / fb_kick / fb_drib_kp / fb_drib_kd / fb_drib_r。
// ③ 管线（每拍顺序固定；速度改变只有两个入口：impulse=瞬时 Δv、force=加速度×dt）：
//      读状态 → 累积冲量（踢球/抢断/解围/停球/拦截）→ 施加冲量
//      → 累积力（重力 / 带球弹簧 / 马格努斯 / 外部施力）→ 空气阻力 → 限速
//      → 位置积分 → 碰撞求解（地面 TOI 子步 / 门柱圆截面 / 门线穿越 / 边界）
//      → 接触摩擦 + 滚动约束 + 静止 → 状态机 → 写回 + 回传
// ④ 外部施力通道：载体实体 1082130445 的变量 fb_fx/fb_fy/fb_fz（单位质量力 m/s²，每拍叠加）
//    —— 任何玩法系统/调试台都可以「直接施加力」，不必改本图。
// ⑤ 单一真值：球的位置/速度/自旋只在本图产生；服务端 kitRender 只做插值运动器，不持有物理。
//
// 六态状态机（mode 随 kit_state 回传，HUD 可读）：
//   0 Airborne 空中   1 Bouncing 刚触地   2 Sliding 贴地滑行（接触点有滑移）
//   3 Rolling 纯滚动  4 Rest 静止         5 Dribbling 带球助力中
//
// 键位（Lua fb-input.lua → 信号 fb_input → 服务端写载体 fb_seq/fb_key）：
//   有球（2.4m 内且球速<8）：1 轻射 10+3.2 / 2 重射 16+4.5+侧旋 / 3 高吊 7+9 /
//                            4 贴地传 12+0.8 / 5 弧线 14+4+交替侧旋 / 6 重置球到脚下
//   无球：1 抢断（2.5m 内 7+4）/ 2 解围（3m 内 14+5）/ 3 停球（2.5m 内且球速>6，吸掉 88% 速度）
//
// 真值：图 1082130436 / 技能配置 1191182341 / 算力载体实体 1082130445
// 铁律：客户端参数序 (iD, list)；编译必须用 dist CLI；客户端无 print，遥测只走 kit_state。
import { g } from 'genshin-ts/runtime/core'

import { chanIncr, chanSendState6 } from '../../client-kit/channels.js'
import { DT_DEFAULT, DT_MAX, DT_MIN, FORCE_PULSE_TICKS, G_DEFAULT, G_MIN } from './physics-step.js'
import { KitSignal } from './signals.js'

// ═════════════════════ 技能变量槽（段 1207959553..568 自持 16 槽全满）═════════════════
const SLOT_TICK = 1207959557n // 拍号（chanIncr 自增）
const S_BX = 1207959553n // 球位置 x
const S_BY = 1207959554n // 球位置 y
const S_BZ = 1207959555n // 球位置 z
const S_VX = 1207959556n
const S_WX = 1207959558n
const S_VY = 1207959559n
const S_VZ = 1207959560n
const S_INIT = 1207959561n // 初始化标记（0=未初始化）
const S_MODE = 1207959562n // 状态机 0..5
const S_PPX = 1207959563n // 上拍玩家 x（差分算玩家速度）
const S_LASTSEQ = 1207959564n // 已消费的输入序号（= 服务器 fb_seq）
const S_WY = 1207959565n
const S_PPZ = 1207959566n
const S_WZ = 1207959567n
const S_COOLDOWN = 1207959568n // 抢断/解围后的带球抑制截止拍
const S_SPINSIGN = 1207959570n // 弧线球侧旋方向（±1，逐次翻转；0=未初始化 ⇒ 取 +1）
// 外力脉冲门控（测试台图已删，569/571 两槽空出来给生产用）
const S_FSEQ = 1207959569n  // 已消费的 fb_f_seq
const S_FWIN = 1207959571n  // 剩余脉冲拍数
const PULSE_TICKS = FORCE_PULSE_TICKS // 与施力面板换算共用一次施力的拍数
const S_LASTSEQ2 = 1207959585n
const S_P2X = 1207959586n
const S_P2Z = 1207959587n
const S_OWNER = 1207959588n
const S_FSEQ2 = 1207959589n
const S_FWIN2 = 1207959590n

// A DSL expression is a live wire, not a stored number. Snapshot values before
// any of their inputs are overwritten later in the same execution chain.
function snapshot(f: any, value: any): any {
  const out = f.localVariable('float')
  out.set(value)
  return out.value
}

// Positive swept-circle discriminant: sqrt(D), not |D|. For a capped 15Hz
// step D <= 4 * stepLength² * (POST_R+BALL_R)²; 12 Newton steps from max(1,D)
// keep absolute root error below 0.00025 even at a tangent. Only runs near a post.
function positiveSqrt(f: any, value: any): any {
  const root = f.localVariable('float')
  root.set(1.0)
  f.doubleBranch(f.greaterThan(value, 1.0), () => { root.set(value) }, () => {})
  for (let i = 0; i < 12; i++) root.set(f.multiplication(0.5, f.addition(root.value, f.division(value, root.value))))
  return root.value
}

// Snapshot both players before selecting an actor. Their position histories must
// never share a slot: switching possession is not player movement.
function playerSnapshot(f: any, carrier: any, pVar: string, cVar: string, xSlot: bigint, zSlot: bigint, seqSlot: bigint, dt: any): any {
  const player = f.localVariable('entity')
  const char = f.localVariable('entity')
  player.set(f.getCustomVariable(carrier, pVar).asType('entity'))
  char.set(f.getCustomVariable(carrier, cVar).asType('entity'))
  const pos = f.localVariable('vec3')
  const velocity = f.localVariable('vec3')
  const seq = f.localVariable('int')
  const key = f.localVariable('int')
  const ready = f.localVariable('bool')
  ready.set(f.logicalAndOperation(f.queryIfEntityIsOnTheField(player.value), f.queryIfEntityIsOnTheField(char.value)))
  pos.set(f.create3dVector(f.querySkillVariableValue(xSlot), 0.0, f.querySkillVariableValue(zSlot)))
  velocity.set(f.create3dVector(0.0, 0.0, 0.0))
  seq.set(0n)
  key.set(0n)
  f.doubleBranch(ready.value, () => {
    pos.set(f.getEntityLocation(char.value))
    seq.set(f.getCustomVariable(player.value, 'fb_seq').asType('int'))
    key.set(f.getCustomVariable(player.value, 'fb_key').asType('int'))
    const s = f.split3dVector(pos.value)
    const delta = f.localVariable('vec3')
    delta.set(f.create3dVector(f.subtraction(s.xComponent, f.querySkillVariableValue(xSlot)), 0.0, f.subtraction(s.zComponent, f.querySkillVariableValue(zSlot))))
    f.doubleBranch(f.logicalAndOperation(f.greaterThan(f.querySkillVariableValue(S_INIT), 0.5), f.lessThan(f._3dVectorModuloOperation(delta.value), PLAYER_JUMP)), () => {
      velocity.set(f._3dVectorZoom(f.division(1.0, dt), delta.value))
      const speed = f._3dVectorModuloOperation(velocity.value)
      f.doubleBranch(f.greaterThan(speed, PLAYER_SPEED_CAP), () => {
        velocity.set(f._3dVectorZoom(f.division(PLAYER_SPEED_CAP, speed), velocity.value))
      }, () => {})
    }, () => {})
    f.setSkillVariable(xSlot, s.xComponent)
    f.setSkillVariable(zSlot, s.zComponent)
  }, () => {})
  const last = f.localVariable('int')
  last.set(f.dataTypeConversion(f.querySkillVariableValue(seqSlot), 'int'))
  f.doubleBranch(f.logicalAndOperation(ready.value, f.lessThan(seq.value, last.value)), () => {
    last.set(0n)
    f.setSkillVariable(seqSlot, 0.0)
  }, () => {})
  return { player: player.value, char: char.value, pos: pos.value, velocity: velocity.value, ready: ready.value, seq: seq.value, key: key.value, last: last.value }
}

function playerForce(f: any, player: any, seqSlot: bigint, winSlot: bigint): any {
  const force = f.localVariable('vec3')
  const win = f.localVariable('int')
  force.set(f.create3dVector(0.0, 0.0, 0.0))
  win.set(0n)
  f.doubleBranch(f.queryIfEntityIsOnTheField(player), () => {
    const seq = f.localVariable('int')
    seq.set(f.getCustomVariable(player, 'fb_f_seq').asType('int'))
    const last = f.dataTypeConversion(f.querySkillVariableValue(seqSlot), 'int')
    const prev = f.dataTypeConversion(f.querySkillVariableValue(winSlot), 'int')
    f.doubleBranch(f.logicalNotOperation(f.equal(seq.value, last)), () => {
      win.set(PULSE_TICKS)
      f.setSkillVariable(seqSlot, f.dataTypeConversion(seq.value, 'float'))
    }, () => {
      f.doubleBranch(f.greaterThan(prev, 0n), () => { win.set(f.subtraction(prev, 1n)) }, () => {})
    })
    f.doubleBranch(f.greaterThan(win.value, 0n), () => {
      force.set(f.create3dVector(
        f.getCustomVariable(player, 'fb_fx').asType('float'),
        f.getCustomVariable(player, 'fb_fy').asType('float'),
        f.getCustomVariable(player, 'fb_fz').asType('float')
      ))
    }, () => {})
  }, () => {})
  f.setSkillVariable(winSlot, f.dataTypeConversion(win.value, 'float'))
  return { force: force.value, win: win.value }
}

// 物理参数槽（首拍从球实体读一次，之后只用技能变量）
const S_P_G = 1207959572n
const S_P_E = 1207959573n
const S_P_MU = 1207959574n
const S_P_ROLL = 1207959575n
const S_P_SPIN = 1207959576n
const S_P_AIR = 1207959577n
const S_P_MAGNUS = 1207959578n
const S_P_MAXV = 1207959579n
const S_P_REST = 1207959580n
const S_P_INIT = 1207959581n
const S_HB = 1207959582n
const S_SEND_PHASE = 1207959592n // 15Hz 下每拍 +10，满27发送：平均0.18s，跨施放保相位。
const S_PSPD1 = 1207959583n
const S_TCD = 1207959584n // 触碰冷却截止拍（deadline 式：触发时写 tick+6，条件 tcd≤tick） // 修1：上拍 pSpd（差分塌缩防护，2 拍滑动最大值的另一半） // S3 心跳计数：静止期连续静止拍数（满 15 发一条 'B' 保 kit-listen 时钟）

// ═════════════════════ 世界几何（field.structure.json / goal.structure.json 实测）═══════════
const BALL_R = 0.25
const SURFACE_Y = 0.0 // 草皮表面 y（场地线 y=0.01 / 门横梁 2.5 / 球初始 0.25 三处互证）
const GROUND_Y = SURFACE_Y + BALL_R // 球心贴地高度
const CENTER_Y = GROUND_Y
const PITCH_X = 52.5 // 底线（门线）
const PITCH_Z = 34.0 // 边线
const GOAL_HALF = 3.6 // 门柱中心 z（门洞 7.2m）
const GOAL_H = 2.5 // 横梁高
const POST_R = 0.06 // 门柱半径（视觉柱径 0.12）
const WALL_E = 0.6 // 边界/门柱反弹保留系数

// ═════════════════════ 默认参数（实体变量缺失时的兜底，绝不让 0 生效）═════════════════════
const E_DEFAULT = 0.5 // 触地法向反弹
const MU_DEFAULT = 0.8 // 库仑摩擦系数（草皮量级）
const ROLL_DEFAULT = 0.06 // 滚动阻力系数：减速度 = 0.06·g ≈ 0.59 m/s²
const SPIN_DEFAULT = 0.03 // 竖直轴自旋（弧线）衰减速率 1/s（真实足球空中近守恒：每秒几个百分点，D797）
const AIR_DEFAULT = 0.05 // 空气阻力速率 1/s（水平与垂直都作用；@10-20m/s 与平方律分段 Cd 巧合
//   接近——真实 a≈0.0104·Cd·v²，Cd 0.45(低速)/0.25(高速)，@10m/s=0.47/@20m/s=1.04，D797）
const MAGNUS_DEFAULT = 0.006 // 马格努斯系数 a = K·(ω×v)（D797 真实量级：CL≤0.25 平方律
//   ⇒ ω=5rad/s,v=15m/s 时 a≈0.45 m/s²；旧 0.08 会得 6 m/s²=0.6g 偏强 ~12×，弧线过弯太急）
const MAXV_DEFAULT = 18.0 // 限速 m/s
const REST_DEFAULT = 0.35 // 静止阈值 m/s
const KICK_DEFAULT = 0.8 // 踢球力度倍率（活参数；2026-11-17 用户「调小整体施加的运动」9.0→5.0 配套降 20%）
// 面板力度硬边界（内核侧夹）：面板图只做累加，实测连按 14 次 → 3.8，
// 水平冲量 38 m/s 被限速夹到 18 而自旋按 38 算 ⇒ 球打滑注能、越跑越快。
// ⚠️ 上限必须 ≤ 球实体 fb_maxv/K1_SPD（22/10 = 2.2），否则超出部分完全无效：
//    实测力度 1.01/1.18/1.42 → 球速 10.1/11.8/14.2（= 10×力度，线性），
//    而 1.88/2.63/3.8 → 全部锁死 18.02（撞限速），只有自旋还在涨。
const POW_MIN = 0.2
const POW_MAX = 2.2
// 踢球自旋 = (冲量/R) × SLIP。纯滚动 = 1.0。
// 0.7 实测（日志 3458）：29 脚比值 p50=0.72，落在 0.62~1.11，全部 < 1.15 ⇒ 不注能，但视觉
// 上偏「滑着转」。调到 0.85 让球更「咬草皮」：比值 p50≈0.85，仍略低于纯滚动（保留真实足球
// 「踢出瞬间打滑、摩擦再把它转起来」的序列），且上限仍远低于会注能的 1.2。
const KICK_SPIN_SLIP = 0.5
const DRIB_KP_DEFAULT = 45.0 // 带球弹簧刚度 1/s²
const DRIB_KD_DEFAULT = 12.0 // 带球相对速度阻尼 1/s
const DRIB_R_DEFAULT = 2.0 // 带球助力半径 m

const DRIB_AHEAD = 1.0 // 带球目标点：玩家前方多远（基础值，慢走适用）
const DRIB_AHEAD_K = 0.25 // 目标距离随速度外推系数：冲刺时前脚步幅 ~0.7-1.0m，目标点
// 必须推出步幅打击区。实测 3461：5.3m/s 冲刺时球贴根位 0.5-0.9m=正处前脚落点 ⇒ 每步踢到球。
// ahead = 1.0 + 0.25·pSpd：走 1.2m/s→1.3m（不变），跑 5.3→2.3m（步幅外）。门半径同系数外推防锯齿。
const DRIB_AMAX = 30.0
// —— 触碰式带球（2026-11-03 用户设计）：不做速度一致的连续拖拽，改为周期性小踢——
const TOUCH_R = 1.2 // 触碰半径：玩家追到球 1.2m 内才「踢」它（不是在外圈就拉）
const TV_K = 1.3 // 触碰后球速 = 玩家速+TV_K（球先快后慢，玩家追上再踢）
const CATCH_K = 1.2 // 追赶模式期望速度增益 = clamp(差距·K, 0.5, 3.0)
const DRIB_AHEAD_PARK = 0.9 // 原地停球目标：面朝前 0.9m
const K_TOPSPIN = 0.001 // 上/下旋气动系数（2026-11-17 量级修正 0.01→0.001：真实升降力上限≈1m/s²，
//   复用 0.08 会得 52m/s²=5.3g 下压当场砸地；0.01 ⇒ 5-7 m/s² 量级，可感知不失控）
const DRIB_VMAX = 4.0 // 带球助力给球的目标速度上限（相对玩家速度，m/s） // 带球助力加速度上限 m/s²（≈3g，追得上但不会瞬移）
const SLIP_ROLL = 0.5 // 接触点滑移 < 此值视为纯滚动 m/s
const SETTLE_VY = 1.0 // 触地 |vy| 低于此值 ⇒ 直接贴地不再弹
const CONTACT_EPS = 0.02 // 贴地判定余量 m
const WARMUP_TICKS = 75n // 开局建图期不做物理
const DRIBBLE_R = 2.4 // 「有球」判定半径（踢球资格）
const KICK_GATE_SPD = 8.0 // 「有球」判定球速上限
const PLAYER_SPEED_CAP = 8.0 // 玩家速度上限（超过视为瞬移，置 0）
const PLAYER_JUMP = 1.5 // 单拍玩家位移超过此值 = 瞬移（不产生速度）
const CARRIER_GUID = 1082130445n
const BALL_GUID = 1077936163n
const CARRIER_RESCUE_DISTANCE = 8.0 // 用户指定水平救援门限；跟随目标独立于控球者
const CARRIER_PLAYER_OFFSET_X = 0.8 // 放玩家旁边；y/旋转始终保留载体当前实值

// 五种出球：[水平速度, 上挑, 侧旋]
const K1_SPD = 10.0
const K1_LIFT = 3.2
const K2_SPD = 16.0
const K2_LIFT = 4.5
const K2_SPIN = 10.0
const K3_SPD = 7.0
const K3_LIFT = 5.0 // 2026-11-17 用户反馈吊球过高调低（9.0→5.0：高度∝lift² 降 ~55%）
const K4_SPD = 12.0
const K4_LIFT = 0.8
const K5_SPD = 14.0
const K5_LIFT = 4.0
const K5_SPIN = 14.0

g.creationSkill({ id: 1082130436, name: '_GSTS_kitLoop' }).on('start', (_evt: any, f: any) => {
  const tick = chanIncr(f, SLOT_TICK)
  // ⚠️ 性能（2026-11-14 真机定谳）：节点图的数据节点**没有缓存**——被 N 个下游消费就执行 N 次。
  // 实测 node 9/96 的两个 queryEntityByGuid 每拍各被拉 14 次，getCustomVariable 57 次、
  // create3dVector 48 次、querySkillVariable 44 次；总帧 1009 vs 唯一节点 592（重复 417 次）。
  // 约 6600 帧/秒的执行量就是客户端卡顿的根。凡扇出 >1 的贵节点一律先物化到局部变量。
  const ballEV = f.localVariable('entity')
  ballEV.set(f.queryEntityByGuid(BALL_GUID))
  const ballE = ballEV.value

  // ═════════════ 1. 参数：首拍从球实体读入技能变量（缺失/为 0 ⇒ 兜底常量）═════════════
  f.doubleBranch(
    f.lessThan(f.dataTypeConversion(f.querySkillVariableValue(S_P_INIT), 'int'), 1n),
    () => {
      const pG = f.getCustomVariable(ballE, 'fb_g').asType('float')
      f.doubleBranch(f.greaterThan(pG, G_MIN), () => { f.setSkillVariable(S_P_G, pG) }, () => { f.setSkillVariable(S_P_G, G_DEFAULT) })
      const pE = f.getCustomVariable(ballE, 'fb_e').asType('float')
      f.doubleBranch(f.greaterThan(pE, 0.01), () => { f.setSkillVariable(S_P_E, pE) }, () => { f.setSkillVariable(S_P_E, E_DEFAULT) })
      const pMu = f.getCustomVariable(ballE, 'fb_mu').asType('float')
      f.doubleBranch(f.greaterThan(pMu, 0.01), () => { f.setSkillVariable(S_P_MU, pMu) }, () => { f.setSkillVariable(S_P_MU, MU_DEFAULT) })
      const pRoll = f.getCustomVariable(ballE, 'fb_roll').asType('float')
      f.doubleBranch(f.greaterThan(pRoll, 0.001), () => { f.setSkillVariable(S_P_ROLL, pRoll) }, () => { f.setSkillVariable(S_P_ROLL, ROLL_DEFAULT) })
      const pSpin = f.getCustomVariable(ballE, 'fb_spin').asType('float')
      f.doubleBranch(f.greaterThan(pSpin, 0.001), () => { f.setSkillVariable(S_P_SPIN, pSpin) }, () => { f.setSkillVariable(S_P_SPIN, SPIN_DEFAULT) })
      const pAir = f.getCustomVariable(ballE, 'fb_air').asType('float')
      f.doubleBranch(f.greaterThan(pAir, 0.001), () => { f.setSkillVariable(S_P_AIR, pAir) }, () => { f.setSkillVariable(S_P_AIR, AIR_DEFAULT) })
      const pMag = f.getCustomVariable(ballE, 'fb_magnus').asType('float')
      f.doubleBranch(f.greaterThan(pMag, 0.001), () => { f.setSkillVariable(S_P_MAGNUS, pMag) }, () => { f.setSkillVariable(S_P_MAGNUS, MAGNUS_DEFAULT) })
      const pMax = f.getCustomVariable(ballE, 'fb_maxv').asType('float')
      f.doubleBranch(f.greaterThan(pMax, 1.0), () => { f.setSkillVariable(S_P_MAXV, pMax) }, () => { f.setSkillVariable(S_P_MAXV, MAXV_DEFAULT) })
      const pRest = f.getCustomVariable(ballE, 'fb_rest').asType('float')
      f.doubleBranch(f.greaterThan(pRest, 0.01), () => { f.setSkillVariable(S_P_REST, pRest) }, () => { f.setSkillVariable(S_P_REST, REST_DEFAULT) })
      f.setSkillVariable(S_P_INIT, 1.0)
    },
    () => {}
  )
  const G = f.querySkillVariableValue(S_P_G)
  const E = f.querySkillVariableValue(S_P_E)
  const MU = f.querySkillVariableValue(S_P_MU)
  const ROLL = f.querySkillVariableValue(S_P_ROLL)

  // ═════════════ 2. 活参数（每拍读球实体，改完下一拍立即生效）═══════════════════════════
  const dtRaw = f.getCustomVariable(ballE, 'fb_dt').asType('float')
  const dt = f.localVariable('float')
  f.doubleBranch(
    f.logicalAndOperation(f.greaterThan(dtRaw, DT_MIN), f.lessThan(dtRaw, DT_MAX)),
    () => { dt.set(dtRaw) },
    () => { dt.set(DT_DEFAULT) }
  )
  const kickRaw = f.getCustomVariable(ballE, 'fb_kick').asType('float')
  const km = f.localVariable('float')  // = fb_kick × 面板力度
  f.doubleBranch(f.greaterThan(kickRaw, 0.05), () => { km.set(kickRaw) }, () => { km.set(KICK_DEFAULT) })
  const kpRaw = f.getCustomVariable(ballE, 'fb_drib_kp').asType('float')
  const kp = f.localVariable('float')
  f.doubleBranch(f.greaterThan(kpRaw, 0.5), () => { kp.set(kpRaw) }, () => { kp.set(DRIB_KP_DEFAULT) })
  const kdRaw = f.getCustomVariable(ballE, 'fb_drib_kd').asType('float')
  const kd = f.localVariable('float')
  f.doubleBranch(f.greaterThan(kdRaw, 0.1), () => { kd.set(kdRaw) }, () => { kd.set(DRIB_KD_DEFAULT) })
  const drRaw = f.getCustomVariable(ballE, 'fb_drib_r').asType('float')
  const dribR = f.localVariable('float')
  f.doubleBranch(f.greaterThan(drRaw, 0.3), () => { dribR.set(drRaw) }, () => { dribR.set(DRIB_R_DEFAULT) })

  // ═════════════ 3. 输入：玩家位置（服务端每拍写 fbvx/fbvz；兜底读角色实体）══════════════
  // 同款物化：carrierE 原被 13 个 getCustomVariable 各拉一次 = 每拍查 13 次实体
  const carrierEV = f.localVariable('entity')
  carrierEV.set(f.queryEntityByGuid(CARRIER_GUID))
  const carrierE = carrierEV.value
  const p1 = playerSnapshot(f, carrierE, 'fb_player1_e', 'fbc_e', S_PPX, S_PPZ, S_LASTSEQ, dt.value)
  const p2 = playerSnapshot(f, carrierE, 'fb_player2_e', 'fb_char2_e', S_P2X, S_P2Z, S_LASTSEQ2, dt.value)
  const actorId = f.localVariable('int')
  actorId.set(1n)
  const ballPos = f.create3dVector(f.querySkillVariableValue(S_BX), 0.0, f.querySkillVariableValue(S_BZ))
  const p1s = f.split3dVector(p1.pos)
  const p2s = f.split3dVector(p2.pos)
  const d1 = f._3dVectorModuloOperation(f._3dVectorSubtraction(ballPos, f.create3dVector(p1s.xComponent, 0.0, p1s.zComponent)))
  const d2 = f._3dVectorModuloOperation(f._3dVectorSubtraction(ballPos, f.create3dVector(p2s.xComponent, 0.0, p2s.zComponent)))
  f.doubleBranch(f.logicalAndOperation(p2.ready, f.logicalOrOperation(f.logicalNotOperation(p1.ready), f.lessThan(d2, d1))), () => { actorId.set(2n) }, () => {})
  // Explicit actions take priority; simultaneous pending mailboxes alternate.
  const pending1 = f.logicalAndOperation(p1.ready, f.greaterThan(p1.seq, p1.last))
  const pending2 = f.logicalAndOperation(p2.ready, f.greaterThan(p2.seq, p2.last))
  f.doubleBranch(pending1, () => {
    actorId.set(1n)
    f.doubleBranch(f.logicalAndOperation(pending2, f.equal(f.querySkillVariableValue(S_OWNER), 1.0)), () => { actorId.set(2n) }, () => {})
  }, () => { f.doubleBranch(pending2, () => { actorId.set(2n) }, () => {}) })
  const activePlayer = f.localVariable('entity')
  const activeChar = f.localVariable('entity')
  const pPos = f.localVariable('vec3')
  const pVel = f.localVariable('vec3')
  const posSrc = f.localVariable('int')
  const drv = f.localVariable('int')
  const keyV = f.localVariable('int')
  const lastSeqV = f.localVariable('int')
  posSrc.set(0n)
  f.doubleBranch(f.equal(actorId.value, 2n), () => {
    activePlayer.set(p2.player); activeChar.set(p2.char); pPos.set(p2.pos); pVel.set(p2.velocity)
    drv.set(p2.seq); keyV.set(p2.key); lastSeqV.set(p2.last)
    f.doubleBranch(p2.ready, () => { posSrc.set(1n) }, () => {})
  }, () => {
    activePlayer.set(p1.player); activeChar.set(p1.char); pPos.set(p1.pos); pVel.set(p1.velocity)
    drv.set(p1.seq); keyV.set(p1.key); lastSeqV.set(p1.last)
    f.doubleBranch(p1.ready, () => { posSrc.set(1n) }, () => {})
  })
  const pPxV = f.localVariable('float')
  const pPzV = f.localVariable('float')
  const vpxV = f.localVariable('float')
  const vpzV = f.localVariable('float')
  pPxV.set(f.split3dVector(pPos.value).xComponent)
  pPzV.set(f.split3dVector(pPos.value).zComponent)
  vpxV.set(f.split3dVector(pVel.value).xComponent)
  vpzV.set(f.split3dVector(pVel.value).zComponent)
  const pstep = f.multiplication(f._3dVectorModuloOperation(pVel.value), dt.value)
  const kickNow = f.greaterThan(drv.value, lastSeqV.value)
  f.doubleBranch(f.logicalNotOperation(kickNow), () => { keyV.set(0n) }, () => {})
  const keyRaw = keyV.value
  const force1 = playerForce(f, p1.player, S_FSEQ, S_FWIN)
  const force2 = playerForce(f, p2.player, S_FSEQ2, S_FWIN2)
  const ext = f.localVariable('vec3')
  ext.set(f._3dVectorAddition(force1.force, force2.force))
  const extS = f.split3dVector(ext.value)
  const extFx = extS.xComponent
  const extFy = extS.yComponent
  const extFz = extS.zComponent
  const fWin = f.localVariable('int')
  fWin.set(f.addition(force1.win, force2.win))

  // ═════════════ 5. 状态读入（技能变量 = 唯一真值）═══════════════════════════════════════
  const bx = f.localVariable('float')
  const by = f.localVariable('float')
  const bz = f.localVariable('float')
  const vx = f.localVariable('float')
  const vy = f.localVariable('float')
  const vz = f.localVariable('float')
  const wx = f.localVariable('float')
  const wy = f.localVariable('float')
  const wz = f.localVariable('float')
  const mode = f.localVariable('int')
  const inited = f.localVariable('float')
  const goalFlag = f.localVariable('int')
  const resetFlag = f.localVariable('int')
  const teleportFlag = f.localVariable('int')
  bx.set(f.querySkillVariableValue(S_BX))
  by.set(f.querySkillVariableValue(S_BY))
  bz.set(f.querySkillVariableValue(S_BZ))
  vx.set(f.querySkillVariableValue(S_VX))
  vy.set(f.querySkillVariableValue(S_VY))
  vz.set(f.querySkillVariableValue(S_VZ))
  wx.set(f.querySkillVariableValue(S_WX))
  wy.set(f.querySkillVariableValue(S_WY))
  wz.set(f.querySkillVariableValue(S_WZ))
  mode.set(f.dataTypeConversion(f.querySkillVariableValue(S_MODE), 'int'))
  inited.set(f.querySkillVariableValue(S_INIT))
  goalFlag.set(0n)
  resetFlag.set(0n)
  teleportFlag.set(0n)

  // ═════════════ 6. 初始化：球放玩家前方 1.5m，静止 ═══════════════════════════════════════
  f.doubleBranch(
    f.logicalAndOperation(f.lessThan(inited.value, 0.5), f.equal(posSrc.value, 1n)),
    () => {
      bx.set(pPxV.value)
      by.set(GROUND_Y)
      bz.set(f.addition(pPzV.value, 1.5))
      vx.set(0.0)
      vy.set(0.0)
      vz.set(0.0)
      wx.set(0.0)
      wy.set(0.0)
      wz.set(0.0)
      mode.set(4n)
      f.setSkillVariable(S_INIT, 1.0)
      teleportFlag.set(1n)
    },
    () => {}
  )

  const warm = f.lessThanOrEqualTo(tick, WARMUP_TICKS)
  // ═════════════ 6.5 S4 静止早退门（2026-11-02 用户「负载=Σ频率×单节点负载」）═══════════════
  // 静止=显式积分的不动点：|v|、|w|≈0、落地、无按键、无外力窗、玩家不在带球圈内、玩家没在动
  // ——这六个条件全真时跳过 §7-§17 物理块是**恒等变换**（不改算法）。
  // ⚠️ pstep<0.01 项（审查必修 A）：'B' 同时是 kit-listen 的时钟——fb_yaw（踢球方向基准）、
  //    玩家位置兜底、角色实体失效重解析全挂在 'B' 上。玩家一动必须照发，否则静止期踢球
  //    用过期 yaw、球朝旧朝向飞（用户每轮流程=复位→调→踢，必踩）。
  // ⚠️ distBP 用**初始化之后**的值求（审查必修 B）：init 拍把球放玩家前方 1.5m<带球圈 ⇒ 门必开，
  //    'B' 必发——可见球从编辑器位走到脚下。warmup 拍在发送门另兜底。
  // ⚠️ 早退范围只有 §7-§17；§18 复位（自守卫）、§20 载体跟随、§21 发送（门控）一律保留
  //    ——载体一停跟，距离节流会把施放率 7.5/s 打到 1.6/s（D615 实测）。
  const bpx = f.subtraction(bx.value, pPxV.value)
  const bpz = f.subtraction(bz.value, pPzV.value)
  const distBP = f._3dVectorModuloOperation(f.create3dVector(bpx, 0.0, bpz))
  const stillSpd = f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value))
  const stillW = f._3dVectorModuloOperation(f.create3dVector(wx.value, wy.value, wz.value))
  const restNow = f.logicalAndOperation(
    f.logicalAndOperation(f.lessThan(stillSpd, 0.01), f.lessThan(stillW, 0.01)),
    f.logicalAndOperation(
      f.lessThan(by.value, f.addition(GROUND_Y, 0.05)),
      f.logicalAndOperation(
        f.equal(keyRaw, 0n),
        f.logicalAndOperation(
          f.equal(fWin.value, 0n),
          f.logicalAndOperation(f.lessThan(pstep, 0.01), f.greaterThan(distBP, dribR.value))
        )
      )
    )
  )
  f.doubleBranch(
    f.logicalAndOperation(f.equal(posSrc.value, 1n), f.logicalAndOperation(f.logicalNotOperation(warm), f.logicalNotOperation(restNow))),
    () => {
      // ═══════════ 7. 架势：玩家速度向量与瞄准方向 ═══════════
      const pSpd = f._3dVectorModuloOperation(f.create3dVector(vpxV.value, 0.0, vpzV.value))
      // dir = 玩家→球（bpx/bpz/distBP 已提升到 §6.5 静止门处）
      const dirX = f.division(bpx, f.addition(distBP, 0.0001))
      const dirZ = f.division(bpz, f.addition(distBP, 0.0001))
      // 瞄准 = **角色朝向**（用户 2026-10-31 口径）：把 (0,0,1) 绕 Y 旋 yaw 度得到世界前向。
      // 兜底：yaw 无效（0 且球在身后）时退回「玩家→球」，避免开局朝向未就绪时踢空。
      const yawDeg = f.split3dVector(f.getEntityRotation(activeChar.value)).yComponent
      const fwdV = f._3dVectorRotation(
        f.create3dVector(0.0, 0.0, 1.0),
        f.create3dVector(0.0, yawDeg, 0.0)
      )
      const fwdS = f.split3dVector(fwdV)
      const aimX = f.localVariable('float')
      const aimZ = f.localVariable('float')
      // 面板：力度倍率 + 右偏/上偏（m/s），latch 在载体变量上，点一次永久生效。
      // ⚠️ 边界夹在**内核侧**（面板图只累加不夹）：实测连按 14 次 +0.2 → powT=3.8，
      //    水平冲量 38 m/s 被限速夹到 18，而自旋按 38 算（152 rad/s，纯滚动只需 72）
      //    ⇒ 接触点滑移 20 m/s，摩擦把滑移转成动能，球越跑越快（实测 vz 17.99→19.01）。
      const powRaw = f.getCustomVariable(activePlayer.value, 'fb_t_pow').asType('float')
      const powT = f.localVariable('float')
      f.doubleBranch(
        f.lessThan(powRaw, POW_MIN),
        () => { powT.set(POW_MIN) },
        () => {
          f.doubleBranch(
            f.greaterThan(powRaw, POW_MAX),
            () => { powT.set(POW_MAX) },
            () => { powT.set(powRaw) }
          )
        }
      )
      // S6（2026-11-02 用户「粒度不够」）：右偏 m/s 改**角度制** fb_t_ang（度，面板每次 ±5°）。
      // 旧 fb_t_right 是"右轴×偏移速度"，偏多少取决于球速，观感不线性；角度制直转踢球方向。
      const angT = f.getCustomVariable(activePlayer.value, 'fb_t_ang').asType('float')
      const offU = f.getCustomVariable(activePlayer.value, 'fb_t_up').asType('float')
      f.doubleBranch(
        f.greaterThan(f._3dVectorModuloOperation(fwdV), 0.5),
        () => {
          aimX.set(fwdS.xComponent)
          aimZ.set(fwdS.zComponent)
        },
        () => {
          aimX.set(dirX)
          aimZ.set(dirZ)
        }
      )
      // 踢球方向 = 前向绕 Y 旋 fb_t_ang 度 × 力度倍率。带球目标仍用**不带角度**的 aim
      // （瞄准偏移只改踢球方向，不影响带球位）；绕 Y 同轴旋转可与 yaw 合成，无兜底路径问题。
      const kickDirV = f._3dVectorRotation(
        f.create3dVector(aimX.value, 0.0, aimZ.value),
        f.create3dVector(0.0, angT, 0.0)
      )
      const kickDirS = f.split3dVector(kickDirV)
      const kickX = f.multiplication(kickDirS.xComponent, powT.value)
      const kickZ = f.multiplication(kickDirS.zComponent, powT.value)

      // ═══════════ 8. 冲量累加器 + 动作分发 ═══════════
      const impX = f.localVariable('float')
      const impY = f.localVariable('float')
      const impZ = f.localVariable('float')
      impX.set(0.0)
      impY.set(0.0)
      impZ.set(0.0)
      const ballSpd0 = f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value))
      // FREEZE-TEST（2026-11-14 用户令）：取消「靠近球(distBP<DRIBBLE_R)+球慢(<KICK_GATE_SPD)」
      // 双门——冲量无数量与位置限制，任何位置任意次按键都生效。kickNow（按键序号新拍去重）
      // 保留 = 一次按键只踢一脚。恢复：还原为下方 logicalAndOperation（distBP/ballSpd0 均在作用域）。
      const hasBall = f.greaterThan(ballSpd0, -1.0) // 恒真（ballSpd0 ≥ 0）
      // const hasBall = f.logicalAndOperation(
      //   f.lessThan(distBP, DRIBBLE_R),
      //   f.lessThan(ballSpd0, KICK_GATE_SPD)
      // )

      f.doubleBranch(
        kickNow,
        () => {
          // —— 6 号键：重置球到脚下（物理结束后统一执行，避免本拍穿越判定拿到跳变）——
          f.doubleBranch(f.equal(keyRaw, 6n), () => { resetFlag.set(1n) }, () => {})
          // —— 有球：五种出球（冲量 = Δv，方向 = 瞄准）——
          f.doubleBranch(
            hasBall,
            () => {
              f.doubleBranch(
                f.equal(keyRaw, 1n),
                () => {
                  impX.set(f.multiplication(kickX, f.multiplication(K1_SPD, km.value)))
                  impZ.set(f.multiplication(kickZ, f.multiplication(K1_SPD, km.value)))
                  impY.set(f.multiplication(K1_LIFT, km.value))
                  wy.set(0.0)
                },
                () => {}
              )
              f.doubleBranch(
                f.equal(keyRaw, 2n),
                () => {
                  impX.set(f.multiplication(kickX, f.multiplication(K2_SPD, km.value)))
                  impZ.set(f.multiplication(kickZ, f.multiplication(K2_SPD, km.value)))
                  impY.set(f.multiplication(K2_LIFT, km.value))
                  wy.set(K2_SPIN)
                },
                () => {}
              )
              f.doubleBranch(
                f.equal(keyRaw, 3n),
                () => {
                  impX.set(f.multiplication(kickX, f.multiplication(K3_SPD, km.value)))
                  impZ.set(f.multiplication(kickZ, f.multiplication(K3_SPD, km.value)))
                  impY.set(f.multiplication(K3_LIFT, km.value))
                  wy.set(0.0)
                },
                () => {}
              )
              f.doubleBranch(
                f.equal(keyRaw, 4n),
                () => {
                  impX.set(f.multiplication(kickX, f.multiplication(K4_SPD, km.value)))
                  impZ.set(f.multiplication(kickZ, f.multiplication(K4_SPD, km.value)))
                  impY.set(f.multiplication(K4_LIFT, km.value))
                  wy.set(0.0)
                },
                () => {}
              )
              f.doubleBranch(
                f.equal(keyRaw, 5n),
                () => {
                  // 弧线球：侧旋方向逐次翻转（存 S_SPINSIGN，初值 0 ⇒ 取 +1）
                  const signOld = f.querySkillVariableValue(S_SPINSIGN)
                  const signNew = f.localVariable('float')
                  f.doubleBranch(
                    f.greaterThan(signOld, 0.0),
                    () => { signNew.set(-1.0) },
                    () => { signNew.set(1.0) }
                  )
                  f.setSkillVariable(S_SPINSIGN, signNew.value)
                  impX.set(f.multiplication(kickX, f.multiplication(K5_SPD, km.value)))
                  impZ.set(f.multiplication(kickZ, f.multiplication(K5_SPD, km.value)))
                  impY.set(f.multiplication(K5_LIFT, km.value))
                  wy.set(f.multiplication(signNew.value, K5_SPIN))
                },
                () => {}
              )
              // 力度同时放大竖直（力度大 ⇒ 又高又远）：修前 powT 只作用水平，
              // 调力度只得到「更快更打滑」，球照样贴地滑 —— 手感像换了台机器不是加了力气。
              impY.set(f.multiplication(impY.value, powT.value))
              // 面板竖直偏移（上偏，m/s）：点一次永久生效，之后每脚都带。绝对量，不被力度放大。
              impY.set(f.addition(impY.value, offU))
              // —— 踢球自旋：由**本拍冲量**推出（不读回写后的 vx/vz；旧的独立块要二次消费
              //    kickNow，会被「本拍写回 S_LASTSEQ」污染 ⇒ 实测踢出 10m/s 但 spin 恒 0）——
              // ⚠️ 乘 KICK_SPIN_SLIP：踢球瞬间球是**打滑**的，不是纯滚动。纯滚动 ω=imp/R 在
              //    力度被限速夹住时给出远超实际的角速度（38/0.25=152，实际 18/0.25=72），
              //    接触点滑移 20 m/s ⇒ 库仑摩擦把滑移转成动能 ⇒ 球越跑越快、突破限速。
              wx.set(f.multiplication(f.division(impZ.value, BALL_R), KICK_SPIN_SLIP))
              wz.set(
                f.multiplication(
                  f.division(f.multiplication(impX.value, -1.0), BALL_R),
                  KICK_SPIN_SLIP
                )
              )
            },
            () => {
              // —— 无球：抢断 / 解围 / 停球 ——
              f.doubleBranch(
                f.logicalAndOperation(f.equal(keyRaw, 1n), f.lessThan(distBP, 2.5)),
                () => {
                  impX.set(f.multiplication(kickX, 7.0))
                  impZ.set(f.multiplication(kickZ, 7.0))
                  impY.set(4.0)
                  f.setSkillVariable(S_COOLDOWN, f.dataTypeConversion(f.addition(tick, 4n), 'float'))
                },
                () => {}
              )
              f.doubleBranch(
                f.logicalAndOperation(f.equal(keyRaw, 2n), f.lessThan(distBP, 3.0)),
                () => {
                  impX.set(f.multiplication(kickX, 14.0))
                  impZ.set(f.multiplication(kickZ, 14.0))
                  impY.set(5.0)
                  f.setSkillVariable(S_COOLDOWN, f.dataTypeConversion(f.addition(tick, 4n), 'float'))
                },
                () => {}
              )
              f.doubleBranch(
                f.logicalAndOperation(
                  f.equal(keyRaw, 3n),
                  f.logicalAndOperation(f.lessThan(distBP, 2.5), f.greaterThan(ballSpd0, 6.0))
                ),
                () => {
                  // 停球 = 反冲量（吸掉 88% 速度），不是直接改速度
                  impX.set(f.multiplication(vx.value, -0.88))
                  impY.set(f.multiplication(vy.value, -0.88))
                  impZ.set(f.multiplication(vz.value, -0.88))
                  wy.set(0.0)
                },
                () => {}
              )
            }
          )
          f.doubleBranch(f.equal(actorId.value, 2n), () => {
            f.setSkillVariable(S_LASTSEQ2, f.dataTypeConversion(drv.value, 'float'))
          }, () => { f.setSkillVariable(S_LASTSEQ, f.dataTypeConversion(drv.value, 'float')) })
          f.setSkillVariable(S_OWNER, f.dataTypeConversion(actorId.value, 'float'))
        },
        () => {}
      )

      // —— 触碰式带球：移动态（pSpd≥0.8）玩家追到球 TOUCH_R 内且球更慢 ⇒ 小踢一脚 ——
      // 走踢球的冲量累加器同槽（积分前生效，vPre 快照捕到触碰后速度，位置当拍走满速）。
      // 方向=玩家速度方向（不是面朝）：转弯时球自由滚，不被朝向拖着横移（用户「怪异转向」的根）。
      const pSpdT = f._3dVectorModuloOperation(f.create3dVector(vpxV.value, 0.0, vpzV.value))
      const tcdDue = f.lessThanOrEqualTo(f.dataTypeConversion(f.querySkillVariableValue(S_TCD), 'int'), tick)
      const touchHit = f.logicalAndOperation(
        f.logicalAndOperation(
          f.greaterThanOrEqualTo(pSpdT, 0.8),
          f.logicalAndOperation(
            f.lessThanOrEqualTo(by.value, f.addition(GROUND_Y, 0.05)),
            f.logicalAndOperation(f.logicalNotOperation(kickNow), tcdDue)
          )
        ),
        f.logicalAndOperation(
          f.lessThan(distBP, TOUCH_R),
          f.lessThan(
            f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value)),
            f.addition(pSpdT, 0.5)
          )
        )
      )
      const ctrlActive = f.localVariable('int')
      ctrlActive.set(0n)
      f.doubleBranch(
        touchHit,
        () => {
          const tvDirX = f.division(vpxV.value, f.addition(pSpdT, 0.0001))
          const tvDirZ = f.division(vpzV.value, f.addition(pSpdT, 0.0001))
          const tvSpd = f.addition(pSpdT, TV_K)
          // 冲量 = 目标速度 − 当前速度（精确落到 dir·(pSpd+TV_K)）
          impX.set(f.addition(impX.value, f.subtraction(f.multiplication(tvDirX, tvSpd), vx.value)))
          impZ.set(f.addition(impZ.value, f.subtraction(f.multiplication(tvDirZ, tvSpd), vz.value)))
          // 自旋同步纯滚动（否则 slip≈9 会吃掉当拍 ~1 m/s：γ=3.5·μ·jn/slip≈0.4）
          wx.set(f.division(f.multiplication(tvDirZ, tvSpd), BALL_R))
          wz.set(f.division(f.multiplication(tvDirX, tvSpd), -1.0 * BALL_R))
          f.setSkillVariable(S_TCD, f.dataTypeConversion(f.addition(tick, 6n), 'float'))
          ctrlActive.set(1n)
        },
        () => {}
      )

      // 施加冲量
      vx.set(f.addition(vx.value, impX.value))
      vy.set(f.addition(vy.value, impY.value))
      vz.set(f.addition(vz.value, impZ.value))
      // —— 拦截（自动）：高速球撞进身体 0.9m 且朝我飞来 ⇒ 沿法线反弹 0.7 ——
      const relLen = f.addition(distBP, 0.0001)
      const nX = f.division(f.subtraction(bx.value, pPxV.value), relLen)
      const nZ = f.division(f.subtraction(bz.value, pPzV.value), relLen)
      const vDotN = f.addition(f.multiplication(vx.value, nX), f.multiplication(vz.value, nZ))
      const hitBody = f.logicalAndOperation(
        f.greaterThan(f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value)), 6.0),
        f.logicalAndOperation(f.lessThan(distBP, 0.55), f.lessThan(vDotN, 0.0))
      )
      f.doubleBranch(
        f.logicalAndOperation(hitBody, f.logicalNotOperation(kickNow)),
        () => {
          // 2026-11-17 拦截改卸力截停（票 27 #1 定谳：日志 3489 tick679 球 21.5m/s
          // 贴地飞近玩家 0.55m，一拍 vx -21.3→+12.7 反号 164°——旧反射 e=0.6×0.7
          // 把高速球猛烈弹回=「抽射后稳定复现的缺帧瞬移」，渲染层三次修复均未打中）。
          // 新语义：球撞身体=截停挡下（e=0.2 反射×25% 保留）：21m/s 入射 → ~1m/s
          // 掉脚边，真实足球「挡球」而非「弹床」。
          const bodyDot = snapshot(f, vDotN)
          vx.set(f.multiplication(f.subtraction(vx.value, f.multiplication(f.multiplication(bodyDot, 1.2), nX)), 0.25))
          vz.set(f.multiplication(f.subtraction(vz.value, f.multiplication(f.multiplication(bodyDot, 1.2), nZ)), 0.25))
          vy.set(f.multiplication(vy.value, 0.5))
        },
        () => {}
      )

      // ═══════════ 9. 力累加器：重力 / 带球弹簧 / 马格努斯 / 外部施力 ═══════════
      const accX = f.localVariable('float')
      const accY = f.localVariable('float')
      const accZ = f.localVariable('float')
      // 外力只在脉冲窗口内生效（窗口外当作 0），重力始终在
      f.doubleBranch(
        f.greaterThan(fWin.value, 0n),
        () => {
          accX.set(extFx)
          accY.set(extFy) // one shared gravity compensation during a force window
          accZ.set(extFz)
        },
        () => {
          accX.set(0.0)
          accY.set(f.multiplication(G, -1.0))
          accZ.set(0.0)
        }
      )
      const groundedBefore = f.lessThanOrEqualTo(by.value, f.addition(GROUND_Y, 0.05))

      // 带球助力（弹簧-阻尼，力而不是速度改写 ⇒ 没有速度悬崖）：
      // 只在落地、未踢球、球没飞走时生效；目标点 = 玩家前方 1.0m
      const ballSpdNow = f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value))
      // —— 门条件三处（2026-11-03 用户「跑动时球跟不上，经常碰撞」归因修正后重写）——
      // dotFront：球-玩家方向与面朝的点积（+1=正前，−1=正后）。
      const dotFront = f.addition(
        f.multiplication(dirX, aimX.value),
        f.multiplication(dirZ, aimZ.value)
      )
      const frontOK = f.greaterThan(dotFront, -0.1)
      // 修1（差分塌缩防护）：vpx 是分量差分，玩家掉头那 1-2 拍位置先减速再反向 ⇒ pSpd 塌到
      // ≈0 ⇒ 旧门 ballSpd<pSpd+3 在转身瞬间关门、助力断供——球被摩擦拖住而玩家已变向加速，
      // 距离塌到腿下（每次变向一次「跟不上」）。修法：门用 2 拍滑动最大值
      const pSpdLastV = f.localVariable('float')
      pSpdLastV.set(pSpd)
      f.doubleBranch(f.equal(f.querySkillVariableValue(1207959591n), f.dataTypeConversion(actorId.value, 'float')), () => {
        pSpdLastV.set(f.querySkillVariableValue(S_PSPD1))
      }, () => {})
      const pSpdLast = pSpdLastV.value
      f.setSkillVariable(1207959591n, f.dataTypeConversion(actorId.value, 'float'))
      const pSpdHold = f.division(
        f.addition(
          f.addition(pSpd, pSpdLast),
          f.absoluteValueOperation(f.subtraction(pSpd, pSpdLast))
        ),
        2.0
      )
      f.setSkillVariable(S_PSPD1, pSpd)
      // —— 触碰式带球（2026-11-03 用户设计裁决）——连续助力删除（它的两个固有症状：
      //    球偏远 2.3m、玩家后方转身球被朝向横拖=「怪异转向」，都来自「目标=玩家位+朝向×距离」
      //    这个公式本身）。剩两个态：
      // ① 追赶：球在身后且更慢（被反超/起步瞬态），在外圈内加速追人——期望速度=
      //    pSpd+clamp(差距·CATCH_K, 0.5, 3.0)，方向指向玩家位置（不是面朝）。
      //    离线仿真 touch-dribble-sim.mjs：周期 1.08s、距离 0.5~2.4m、球不失联。
      // ② 原地停球：玩家几乎站定（pSpd<0.8）球又慢又近 ⇒ 软弹簧停到面朝前 0.9m。
      const behindP = f.lessThan(f.addition(f.multiplication(bpx, vpxV.value), f.multiplication(bpz, vpzV.value)), 0.0)
      const pxSide = f.subtraction(pPxV.value, bx.value)
      const pzSide = f.subtraction(pPzV.value, bz.value)
      const gapLen = f._3dVectorModuloOperation(f.create3dVector(pxSide, 0.0, pzSide))
      const catchGap = f.localVariable('float')
      f.doubleBranch(
        f.greaterThan(f.multiplication(gapLen, CATCH_K), 3.0),
        () => { catchGap.set(3.0) },
        () => {
          f.doubleBranch(
            f.lessThan(f.multiplication(gapLen, CATCH_K), 0.5),
            () => { catchGap.set(0.5) },
            () => { catchGap.set(f.multiplication(gapLen, CATCH_K)) }
          )
        }
      )
      const catchOn = f.logicalAndOperation(
        f.logicalAndOperation(
          f.greaterThanOrEqualTo(pSpd, 0.8),
          f.logicalAndOperation(behindP, groundedBefore)
        ),
        f.logicalAndOperation(
          f.logicalNotOperation(kickNow),
          f.logicalAndOperation(
            f.lessThan(gapLen, f.addition(dribR.value, f.multiplication(pSpd, DRIB_AHEAD_K))),
            f.lessThan(
              f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value)),
              f.addition(pSpdHold, 0.5)
            )
          )
        )
      )
      f.doubleBranch(
        catchOn,
        () => {
          // 追赶方向：指向玩家（gap 归一）
          const cDirX = f.division(pxSide, f.addition(gapLen, 0.0001))
          const cDirZ = f.division(pzSide, f.addition(gapLen, 0.0001))
          const wantV = f.addition(pSpd, catchGap.value)
          const aCX = f.division(f.subtraction(f.multiplication(cDirX, wantV), vx.value), 0.32)
          const aCZ = f.division(f.subtraction(f.multiplication(cDirZ, wantV), vz.value), 0.32)
          const am = f._3dVectorModuloOperation(f.create3dVector(aCX, 0.0, aCZ))
          const sc = f.localVariable('float')
          f.doubleBranch(
            f.greaterThan(am, DRIB_AMAX),
            () => { sc.set(f.division(DRIB_AMAX, am)) },
            () => { sc.set(1.0) }
          )
          accX.set(f.addition(accX.value, f.multiplication(aCX, sc.value)))
          accZ.set(f.addition(accZ.value, f.multiplication(aCZ, sc.value)))
          ctrlActive.set(1n)
        },
        () => {
          // 原地停球（软弹簧，dv 上限 1.5）
          f.doubleBranch(
            f.logicalAndOperation(
              f.logicalAndOperation(f.lessThan(pSpd, 0.8), groundedBefore),
              f.logicalAndOperation(
                f.lessThan(
                  f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value)),
                  0.6
                ),
                f.lessThan(distBP, 1.6)
              )
            ),
            () => {
              // Clamp along the facing direction, rather than world +X/+Z.
              // A stationary player facing -X/-Z must park the ball just as +X/+Z.
              const along = f.addition(f.multiplication(bpx, aimX.value), f.multiplication(bpz, aimZ.value))
              const desiredRaw = f.multiplication(f.subtraction(DRIB_AHEAD_PARK, along), 0.45)
              const desired = f.localVariable('float')
              f.doubleBranch(f.lessThan(desiredRaw, 0.0), () => { desired.set(0.0) }, () => {
                f.doubleBranch(f.greaterThan(desiredRaw, 1.5), () => { desired.set(1.5) }, () => { desired.set(desiredRaw) })
              })
              accX.set(f.addition(accX.value, f.division(f.subtraction(f.multiplication(aimX.value, desired.value), vx.value), 0.32)))
              accZ.set(f.addition(accZ.value, f.division(f.subtraction(f.multiplication(aimZ.value, desired.value), vz.value), 0.32)))
              ctrlActive.set(1n)
            },
            () => {}
          )
        }
      )

      // 马格努斯：只在空中（a = K·ω×v）
      f.doubleBranch(
        f.logicalNotOperation(groundedBefore),
        () => {
          // 侧旋（弧线/香蕉球）wy：a = K·(ŷ·wy)×v = K·wy·(vz, 0, −vx)
          const magK = f.multiplication(f.querySkillVariableValue(S_P_MAGNUS), wy.value)
          accX.set(f.addition(accX.value, f.multiplication(magK, vz.value)))
          accZ.set(f.subtraction(accZ.value, f.multiplication(magK, vx.value)))
          // 上/下旋气动（2026-11-03 用户「上下旋转影响落地快慢」）：y 分量 (ω×v)_y =
          // wz·vx − wx·vz，独立系数 K_TOPSPIN=0.01（踢球 wx≈36 rad/s 是侧旋 2.6 倍，
          // 复用 fb_magnus=0.08 ⇒ 52m/s²=5.3g 当场砸地；0.01 ⇒ 5-7m/s² 可感知不失控）。
          // 上旋（wx 与滚动同向）⇒ 分量负=下压更坠；下旋 ⇒ 抬升滞空。
          // 贴地滚动 wx=v/R≈40+ 进不了本分支（air-only 门），不会假砸地。
          // ⚠️ 2026-11-17 量级修正（用户裁决：上下旋影响落地是真实物理，修力度不除项）：
          // 旧 K_TOPSPIN=0.01 在抽射场景（wz 带滚动自旋 v/R≈−56 rad/s 飞上空中，
          // air-only 门判 y 挡不住它）给到 0.01×(−56×21)≈−12 m/s²=fb_g 的 3 倍假重力
          // （日志 3496 Δvy 实测 −2.1 vs 理论 −0.55）。真实马格努斯升降力上限
          // ≈1 m/s²（C_L 饱和 0.25，@20m/s，D797）⇒ 系数 0.01→0.001：
          // 0.001×(−56×21)≈−1.2 m/s²，旋转影响可感知（乒乓球级）不再压扁抛物线。
          accY.set(f.addition(
            accY.value,
            f.multiplication(
              K_TOPSPIN,
              f.subtraction(
                f.multiplication(wz.value, vx.value),
                f.multiplication(wx.value, vz.value)
              )
            )
          ))
        },
        () => {}
      )

      // ═══════════ 10. 积分：v += a·dt → 空气阻力 → 限速 → x += v̄·dt ═══════════
      // 位置用「施力前/后速度平均」（二阶）：纯重力下等价于 x += v·dt + ½a·dt²，
      // 15Hz 的弹道高度误差从 22% 降到 ~2%（旧实现半隐式欧拉，每次弹跳都偏矮）。
      const vxPre = snapshot(f, vx.value)
      const vyPre = snapshot(f, vy.value)
      const vzPre = snapshot(f, vz.value)
      vx.set(f.addition(vx.value, f.multiplication(accX.value, dt.value)))
      vy.set(f.addition(vy.value, f.multiplication(accY.value, dt.value)))
      vz.set(f.addition(vz.value, f.multiplication(accZ.value, dt.value)))
      const airK = f.subtraction(1.0, f.multiplication(f.querySkillVariableValue(S_P_AIR), dt.value))
      vx.set(f.multiplication(vx.value, airK))
      vy.set(f.multiplication(vy.value, airK))
      vz.set(f.multiplication(vz.value, airK))
      // 自旋：wx/wz 交给接触约束（这里只加很小的空气衰减），wy 是弧线自旋
      wx.set(f.multiplication(wx.value, airK))
      wz.set(f.multiplication(wz.value, airK))
      wy.set(f.multiplication(wy.value, f.subtraction(1.0, f.multiplication(f.querySkillVariableValue(S_P_SPIN), dt.value))))
      // 限速在**位置积分前**（旧实现放在最后 ⇒ 20m/s 的解围球先走 1.33m 再被夹）
      const spPre = f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value))
      f.doubleBranch(
        f.greaterThan(spPre, f.querySkillVariableValue(S_P_MAXV)),
        () => {
          const kMax = snapshot(f, f.division(f.querySkillVariableValue(S_P_MAXV), spPre))
          vx.set(f.multiplication(vx.value, kMax))
          vy.set(f.multiplication(vy.value, kMax))
          vz.set(f.multiplication(vz.value, kMax))
        },
        () => {}
      )
      // 位置快照（TOI / 门线穿越都用它），速度保持不变
      const bx0 = snapshot(f, bx.value)
      const by0 = snapshot(f, by.value)
      const bz0 = snapshot(f, bz.value)
      const halfDt = f.multiplication(dt.value, 0.5)
      bx.set(f.addition(bx0, f.multiplication(f.addition(vxPre, vx.value), halfDt)))
      by.set(f.addition(by0, f.multiplication(f.addition(vyPre, vy.value), halfDt)))
      bz.set(f.addition(bz0, f.multiplication(f.addition(vzPre, vz.value), halfDt)))

      // ═══════════ 11. 地面接触（含 TOI 子步：消除穿透与「反弹漏重力」）═══════════
      const jn = f.localVariable('float')
      const contact = f.localVariable('int') // 0=空中 1=静息接触 2=撞击
      jn.set(0.0)
      contact.set(0n)
      const belowGround = f.lessThan(by.value, GROUND_Y)
      const vyAbs = f._3dVectorModuloOperation(f.create3dVector(0.0, vy.value, 0.0))
      const hardHitV = f.localVariable('bool')
      hardHitV.set(f.logicalAndOperation(
        belowGround,
        f.logicalAndOperation(f.lessThan(vy.value, 0.0), f.greaterThan(vyAbs, SETTLE_VY))
      ))
      const hardHit = hardHitV.value
      f.doubleBranch(
        hardHit,
        () => {
          // 撞击时刻 t* = (y0 − 地面) / (y0 − y1)，只在本拍内，用解析式代替子步循环
          const denom = f.subtraction(by0, by.value)
          const tRaw = f.division(f.subtraction(by0, GROUND_Y), f.addition(denom, 0.0001))
          const tHit = f.localVariable('float')
          f.doubleBranch(
            f.lessThan(tRaw, 0.0),
            () => { tHit.set(0.0) },
            () => {
              f.doubleBranch(
                f.greaterThan(tRaw, 1.0),
                () => { tHit.set(1.0) },
                () => { tHit.set(tRaw) }
              )
            }
          )
          // 撞击时刻的速度：v(t*) = v_拍末 − a·dt·(1−t*)（重力还在往下加，不能拿拍末速度当撞击速度）
          // ⚠️ 必须先物化：vyHit 被 vyOut 与 jn 两处消费，而中间有 `vy.set(vyOut)`；
          //   延迟求值会让 jn 读到反弹后的 vy ⇒ jn 负 ⇒ gamma 负 ⇒ 摩擦加能量（实测弹跳 +20~29%）。
          const vyHitV = f.localVariable('float')
          vyHitV.set(f.subtraction(vy.value, f.multiplication(f.multiplication(accY.value, dt.value), f.subtraction(1.0, tHit.value))))
          const vyOut = f.multiplication(f.multiplication(vyHitV.value, -1.0), E)
          by.set(f.addition(GROUND_Y, f.multiplication(
            f.multiplication(vyOut, dt.value),
            f.subtraction(1.0, tHit.value)
          )))
          // 2026-11-17 反弹高度封顶（票 27 #3 空中反弹）：dt 粗拍下强弹一步抬
          // vyOut·dt·(1−t*) 可达 0.56m（日志 3489：反弹点 y 最高 0.81）——视觉=没
          // 落地就在半空弹起。钳 0.18（≈一拍正常上升量），弹起交给下一拍积分。
          f.doubleBranch(
            f.greaterThan(by.value, f.addition(GROUND_Y, 0.18)),
            () => { by.set(f.addition(GROUND_Y, 0.18)) },
            () => {}
          )
          vy.set(vyOut)
          jn.set(f.multiplication(f.multiplication(vyHitV.value, -1.0), f.addition(1.0, E)))
          contact.set(2n)
        },
        () => {}
      )
      f.doubleBranch(
        f.logicalAndOperation(
          f.logicalNotOperation(hardHit),
          f.lessThanOrEqualTo(by.value, f.addition(GROUND_Y, CONTACT_EPS))
        ),
        () => {
          by.set(GROUND_Y)
          vy.set(0.0)
          jn.set(f.multiplication(G, dt.value))
          contact.set(1n)
        },
        () => {}
      )

      // ═══════════ 12. 接触摩擦（法向冲量 + 库仑上限 + 自旋耦合）═══════════════════
      //   Δslip = 3.5·J ⇒ 零化滑移需要 J = −s/3.5；库仑上限 |J| ≤ μ·jn ⇒ γ = min(1, 3.5·μ·jn/|s|)
      //   （旧实现漏了 3.5，实际摩擦只有 μ/3.5 —— 真机滑行减速 2.10m/s² 的指纹）
      f.doubleBranch(
        f.greaterThan(contact.value, 0n),
        () => {
          const sx = f.addition(vx.value, f.multiplication(wz.value, BALL_R))
          const sz = f.subtraction(vz.value, f.multiplication(wx.value, BALL_R))
          const slip = f._3dVectorModuloOperation(f.create3dVector(sx, 0.0, sz))
          const gRaw = f.division(
            f.multiplication(f.multiplication(3.5, MU), jn.value),
            f.addition(slip, 0.001)
          )
          const gamma = f.localVariable('float')
          f.doubleBranch(f.greaterThan(gRaw, 1.0), () => { gamma.set(1.0) }, () => { gamma.set(gRaw) })
          const aD = snapshot(f, f.division(f.multiplication(gamma.value, sx), -3.5))
          const bD = snapshot(f, f.division(f.multiplication(gamma.value, sz), -3.5))
          vx.set(f.addition(vx.value, aD))
          vz.set(f.addition(vz.value, bD))
          wx.set(f.addition(wx.value, f.division(f.multiplication(-2.5, bD), BALL_R)))
          wz.set(f.addition(wz.value, f.division(f.multiplication(2.5, aD), BALL_R)))
          const sx2 = f.addition(vx.value, f.multiplication(wz.value, BALL_R))
          const sz2 = f.subtraction(vz.value, f.multiplication(wx.value, BALL_R))
          const slip2 = f._3dVectorModuloOperation(f.create3dVector(sx2, 0.0, sz2))
          // 纯滚动：滚动阻力（恒定减速度，与帧率无关）+ 把自旋锁到滚动约束
          f.doubleBranch(
            f.lessThan(slip2, SLIP_ROLL),
            () => {
              const spH = f._3dVectorModuloOperation(f.create3dVector(vx.value, 0.0, vz.value))
              const decel = f.multiplication(f.multiplication(ROLL, G), dt.value)
              const keep = f.localVariable('float')
              f.doubleBranch(
                f.greaterThan(spH, decel),
                () => { keep.set(f.division(f.subtraction(spH, decel), spH)) },
                () => { keep.set(0.0) }
              )
              vx.set(f.multiplication(vx.value, keep.value))
              vz.set(f.multiplication(vz.value, keep.value))
              wx.set(f.division(vz.value, BALL_R))
              wz.set(f.division(f.multiplication(vx.value, -1.0), BALL_R))
            },
            () => {}
          )
        },
        () => {}
      )

      // ═══════════ 13. 静止（平滑衰减，不再「0.36→0 一拍断崖」）═══════════════════════
      const sp1 = f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value))
      f.doubleBranch(
        f.logicalAndOperation(f.greaterThan(contact.value, 0n), f.lessThan(sp1, f.querySkillVariableValue(S_P_REST))),
        () => {
          vx.set(f.multiplication(vx.value, 0.5))
          vz.set(f.multiplication(vz.value, 0.5))
          vy.set(0.0)
        },
        () => {}
      )
      const sp2 = f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value))
      f.doubleBranch(
        f.lessThan(sp2, f.multiplication(f.querySkillVariableValue(S_P_REST), 0.25)),
        () => {
          vx.set(0.0)
          vy.set(0.0)
          vz.set(0.0)
          wx.set(0.0)
          wz.set(0.0)
          wy.set(f.multiplication(wy.value, 0.5))
        },
        () => {}
      )

      // ═══════════ 14. 门柱（扫掠圆检测：p0→p1 线段与圆柱截面求交，快球也不穿柱）═════
      //   旧实现是 1.2×1.2m 的方盒、且在进球判定之后 ⇒ 一半的必进球被"隐形门柱"弹回（离线 53.5% 判错）。
      //   现在：解 |p(t) − c|² = (POST_R+R)² 的小二次方程，取最早交点；法线 = 交点−柱心。
      const absX = f._3dVectorModuloOperation(f.create3dVector(bx.value, 0.0, 0.0))
      const absX0 = f._3dVectorModuloOperation(f.create3dVector(bx0, 0.0, 0.0))
      const postReach = f.addition(POST_R, BALL_R)
      const reach2 = f.multiplication(postReach, postReach)
      const stepX = snapshot(f, f.subtraction(absX, absX0))
      const stepZ = snapshot(f, f.subtraction(bz.value, bz0))
      const stepSq = f.addition(f.multiplication(stepX, stepX), f.multiplication(stepZ, stepZ))
      const hasStep = f.greaterThan(stepSq, 0.000001)
      const belowBar = f.lessThan(by.value, f.addition(GOAL_H, postReach))
      const sgnX = f.localVariable('float')
      f.doubleBranch(
        f.greaterThanOrEqualTo(bx.value, 0.0),
        () => { sgnX.set(1.0) },
        () => { sgnX.set(-1.0) }
      )
      const postX = f.subtraction(absX0, PITCH_X)
      // —— 前柱（z = +3.6）——
      const p0zP = f.subtraction(bz0, GOAL_HALF)
      const cP = f.subtraction(
        f.addition(f.multiplication(postX, postX), f.multiplication(p0zP, p0zP)),
        reach2
      )
      const bP = f.multiplication(
        2.0,
        f.addition(f.multiplication(postX, stepX), f.multiplication(p0zP, stepZ))
      )
      const discP = f.subtraction(f.multiplication(bP, bP), f.multiplication(f.multiplication(4.0, stepSq), cP))
      f.doubleBranch(
        f.logicalAndOperation(
          f.logicalAndOperation(f.greaterThan(discP, 0.0), f.greaterThan(cP, 0.0)),
          f.logicalAndOperation(hasStep, belowBar)
        ),
        () => {
          const sqrtD = positiveSqrt(f, discP)
          const tRaw = f.division(
            f.subtraction(f.multiplication(bP, -1.0), sqrtD),
            f.multiplication(2.0, stepSq)
          )
          f.doubleBranch(f.logicalAndOperation(f.greaterThanOrEqualTo(tRaw, 0.0), f.lessThanOrEqualTo(tRaw, 1.0)), () => {
          const tHit = f.localVariable('float')
          f.doubleBranch(
            f.lessThan(tRaw, 0.0),
            () => { tHit.set(0.0) },
            () => {
              f.doubleBranch(
                f.greaterThan(tRaw, 1.0),
                () => { tHit.set(1.0) },
                () => { tHit.set(tRaw) }
              )
            }
          )
          const cX = f.addition(postX, f.multiplication(tHit.value, stepX))
          const cZ = f.addition(p0zP, f.multiplication(tHit.value, stepZ))
          const distC = f._3dVectorModuloOperation(f.create3dVector(cX, 0.0, cZ))
          const nX = snapshot(f, f.division(cX, f.addition(distC, 0.0001)))
          const nZ = snapshot(f, f.division(cZ, f.addition(distC, 0.0001)))
          bx.set(f.multiplication(sgnX.value, f.addition(PITCH_X, f.multiplication(nX, postReach))))
          bz.set(f.addition(GOAL_HALF, f.multiplication(nZ, postReach)))
          const vxM = f.multiplication(sgnX.value, vx.value)
          const vn = snapshot(f, f.addition(f.multiplication(vxM, nX), f.multiplication(vz.value, nZ)))
          f.doubleBranch(
            f.lessThan(vn, 0.0),
            () => {
              vx.set(f.multiplication(sgnX.value, f.subtraction(vxM, f.multiplication(f.multiplication(vn, f.addition(1.0, WALL_E)), nX))))
              vz.set(f.subtraction(vz.value, f.multiplication(f.multiplication(vn, f.addition(1.0, WALL_E)), nZ)))
            },
            () => {}
          )
          }, () => {})
        },
        () => {}
      )
      // —— 后柱（z = −3.6）——
      const p0zN = f.addition(bz0, GOAL_HALF)
      const cN = f.subtraction(
        f.addition(f.multiplication(postX, postX), f.multiplication(p0zN, p0zN)),
        reach2
      )
      const bN = f.multiplication(
        2.0,
        f.addition(f.multiplication(postX, stepX), f.multiplication(p0zN, stepZ))
      )
      const discN = f.subtraction(f.multiplication(bN, bN), f.multiplication(f.multiplication(4.0, stepSq), cN))
      f.doubleBranch(
        f.logicalAndOperation(
          f.logicalAndOperation(f.greaterThan(discN, 0.0), f.greaterThan(cN, 0.0)),
          f.logicalAndOperation(hasStep, belowBar)
        ),
        () => {
          const sqrtD = positiveSqrt(f, discN)
          const tRaw = f.division(
            f.subtraction(f.multiplication(bN, -1.0), sqrtD),
            f.multiplication(2.0, stepSq)
          )
          f.doubleBranch(f.logicalAndOperation(f.greaterThanOrEqualTo(tRaw, 0.0), f.lessThanOrEqualTo(tRaw, 1.0)), () => {
          const tHit = f.localVariable('float')
          f.doubleBranch(
            f.lessThan(tRaw, 0.0),
            () => { tHit.set(0.0) },
            () => {
              f.doubleBranch(
                f.greaterThan(tRaw, 1.0),
                () => { tHit.set(1.0) },
                () => { tHit.set(tRaw) }
              )
            }
          )
          const cX = f.addition(postX, f.multiplication(tHit.value, stepX))
          const cZ = f.addition(p0zN, f.multiplication(tHit.value, stepZ))
          const distC = f._3dVectorModuloOperation(f.create3dVector(cX, 0.0, cZ))
          const nX = snapshot(f, f.division(cX, f.addition(distC, 0.0001)))
          const nZ = snapshot(f, f.division(cZ, f.addition(distC, 0.0001)))
          bx.set(f.multiplication(sgnX.value, f.addition(PITCH_X, f.multiplication(nX, postReach))))
          bz.set(f.addition(f.multiplication(GOAL_HALF, -1.0), f.multiplication(nZ, postReach)))
          const vxM = f.multiplication(sgnX.value, vx.value)
          const vn = snapshot(f, f.addition(f.multiplication(vxM, nX), f.multiplication(vz.value, nZ)))
          f.doubleBranch(
            f.lessThan(vn, 0.0),
            () => {
              vx.set(f.multiplication(sgnX.value, f.subtraction(vxM, f.multiplication(f.multiplication(vn, f.addition(1.0, WALL_E)), nX))))
              vz.set(f.subtraction(vz.value, f.multiplication(f.multiplication(vn, f.addition(1.0, WALL_E)), nZ)))
            },
            () => {}
          )
          }, () => {})
        },
        () => {}
      )

      // ═══════════ 15. 门线穿越（插值，快球不漏；进球先于边界反弹）═══════════════════
      const absX2 = f._3dVectorModuloOperation(f.create3dVector(bx.value, 0.0, 0.0))
      const goalHit = f.localVariable('int')
      goalHit.set(0n)
      f.doubleBranch(
        f.greaterThan(absX2, PITCH_X),
        () => {
          const denomX = f.addition(f.subtraction(absX2, absX0), 0.0001)
          const tC = f.division(f.subtraction(PITCH_X, absX0), denomX)
          const zc = f.addition(bz0, f.multiplication(tC, f.subtraction(bz.value, bz0)))
          const yc = f.addition(by0, f.multiplication(tC, f.subtraction(by.value, by0)))
          const inMouth = f.lessThan(
            f._3dVectorModuloOperation(f.create3dVector(0.0, 0.0, zc)),
            f.subtraction(GOAL_HALF, POST_R)
          )
          const underBarC = f.lessThan(yc, GOAL_H)
          f.doubleBranch(
            f.logicalAndOperation(inMouth, underBarC),
            () => { goalHit.set(1n) },
            () => {}
          )
        },
        () => {}
      )
      f.doubleBranch(
        f.equal(goalHit.value, 1n),
        () => {
          goalFlag.set(1n)
          bx.set(0.0)
          by.set(CENTER_Y)
          bz.set(0.0)
          vx.set(0.0)
          vy.set(0.0)
          vz.set(0.0)
          wx.set(0.0)
          wy.set(0.0)
          wz.set(0.0)
        },
        () => {}
      )

      // ═══════════ 16. 边界反弹（边线一律弹；底线只在「不是进球」时弹）════════════════
      f.doubleBranch(
        f.greaterThan(f._3dVectorModuloOperation(f.create3dVector(0.0, 0.0, bz.value)), f.subtraction(PITCH_Z, BALL_R)),
        () => {
          const signZ = f.localVariable('float')
          f.doubleBranch(f.greaterThan(bz.value, 0.0), () => { signZ.set(1.0) }, () => { signZ.set(-1.0) })
          const wallZ = f.multiplication(signZ.value, f.subtraction(PITCH_Z, f.addition(BALL_R, 0.05)))
          const vzOut = f.multiplication(vz.value, -WALL_E)
          // 2026-11-17 反弹外推（票 27 #1 全量定谳）：旧「钳回贴墙」=位置回撤 0.3~0.8m
          // +速度 160° 翻转同拍（日志 3489 二十拍 ratio 0.1~0.5 不自洽），渲染被甩开
          // =缺帧瞬移第一现场。改 TOI 出射外推（同地面反弹法）：反弹点贴墙、剩余
          // 时间沿出射方向前进，位置轨迹连续。
          const tRawW = f.division(
            f.subtraction(wallZ, bz0),
            f.addition(f.subtraction(bz.value, bz0), 0.0001)
          )
          const tW = f.localVariable('float')
          f.doubleBranch(
            f.lessThan(tRawW, 0.0),
            () => { tW.set(0.0) },
            () => {
              f.doubleBranch(
                f.greaterThan(tRawW, 1.0),
                () => { tW.set(1.0) },
                () => { tW.set(tRawW) }
              )
            }
          )
          bz.set(f.addition(
            wallZ,
            f.multiplication(f.multiplication(vzOut, dt.value), f.subtraction(1.0, tW.value))
          ))
          vz.set(vzOut)
          vx.set(f.multiplication(vx.value, 0.9))
        },
        () => {}
      )
      // 门洞内（|z| < 3.54 且 y < 2.5）不放墙：让球真的越过 52.5 的门线（否则球心到 52.25 就被弹回，
      //   16m/s 时约 23% 的必进球会被"提前反弹"吃掉）
      const inMouthNow = f.logicalAndOperation(
        f.lessThan(
          f._3dVectorModuloOperation(f.create3dVector(0.0, 0.0, bz.value)),
          f.subtraction(GOAL_HALF, POST_R)
        ),
        f.lessThan(by.value, GOAL_H)
      )
      f.doubleBranch(
        f.logicalAndOperation(
          f.greaterThan(absX2, f.subtraction(PITCH_X, BALL_R)),
          f.logicalAndOperation(f.equal(goalHit.value, 0n), f.logicalNotOperation(inMouthNow))
        ),
        () => {
          const signX = f.localVariable('float')
          f.doubleBranch(f.greaterThan(bx.value, 0.0), () => { signX.set(1.0) }, () => { signX.set(-1.0) })
          const wallX = f.multiplication(signX.value, f.subtraction(PITCH_X, f.addition(BALL_R, 0.1)))
          const vxOut = f.multiplication(vx.value, -WALL_E)
          // 同 z 墙：TOI 出射外推防位置回撤（票 27 #1，tick679 在 x=-52.1 场角反弹）
          const tRawX = f.division(
            f.subtraction(wallX, bx0),
            f.addition(f.subtraction(bx.value, bx0), 0.0001)
          )
          const tX = f.localVariable('float')
          f.doubleBranch(
            f.lessThan(tRawX, 0.0),
            () => { tX.set(0.0) },
            () => {
              f.doubleBranch(
                f.greaterThan(tRawX, 1.0),
                () => { tX.set(1.0) },
                () => { tX.set(tRawX) }
              )
            }
          )
          bx.set(f.addition(
            wallX,
            f.multiplication(f.multiplication(vxOut, dt.value), f.subtraction(1.0, tX.value))
          ))
          vx.set(vxOut)
          vz.set(f.multiplication(vz.value, 0.9))
        },
        () => {}
      )

      // ═══════════ 17. 状态机（扁平守卫，不做深嵌套）═══════════════════════════════════
      const spFinal = f._3dVectorModuloOperation(f.create3dVector(vx.value, vy.value, vz.value))
      const sxF = f.addition(vx.value, f.multiplication(wz.value, BALL_R))
      const szF = f.subtraction(vz.value, f.multiplication(wx.value, BALL_R))
      const slipF = f._3dVectorModuloOperation(f.create3dVector(sxF, 0.0, szF))
      const touching = f.logicalAndOperation(
        f.greaterThan(contact.value, 0n),
        f.lessThanOrEqualTo(by.value, f.addition(GROUND_Y, CONTACT_EPS))
      )
      mode.set(0n)
      f.doubleBranch(touching, () => { mode.set(2n) }, () => {})
      f.doubleBranch(f.equal(contact.value, 2n), () => { mode.set(1n) }, () => {})
      f.doubleBranch(
        f.logicalAndOperation(touching, f.lessThan(spFinal, f.querySkillVariableValue(S_P_REST))),
        () => { mode.set(4n) },
        () => {}
      )
      f.doubleBranch(
        f.logicalAndOperation(
          touching,
          f.logicalAndOperation(
            f.greaterThanOrEqualTo(spFinal, f.querySkillVariableValue(S_P_REST)),
            f.lessThan(slipF, SLIP_ROLL)
          )
        ),
        () => { mode.set(3n) },
        () => {}
      )
      f.doubleBranch(f.equal(ctrlActive.value, 1n), () => { mode.set(5n) }, () => {})
    },
    () => {}
  )

  // ═════════════ 18. 重置（6 号键）：放在物理之后，避免本拍穿越/TOI 拿到跳变 ═════════════
  f.doubleBranch(
    f.equal(resetFlag.value, 1n),
    () => {
      const relX = f.subtraction(bx.value, pPxV.value)
      const relZ = f.subtraction(bz.value, pPzV.value)
      const relLen = snapshot(f, f.addition(f._3dVectorModuloOperation(f.create3dVector(relX, 0.0, relZ)), 0.0001))
      const dirXV = f.localVariable('float')
      const dirZV = f.localVariable('float')
      dirXV.set(f.division(relX, relLen))
      dirZV.set(f.division(relZ, relLen))
      bx.set(f.addition(pPxV.value, f.multiplication(dirXV.value, 1.5)))
      by.set(GROUND_Y)
      bz.set(f.addition(pPzV.value, f.multiplication(dirZV.value, 1.5)))
      vx.set(0.0)
      vy.set(0.0)
      vz.set(0.0)
      wx.set(0.0)
      wy.set(0.0)
      wz.set(0.0)
      mode.set(4n)
    },
    () => {}
  )

  f.doubleBranch(f.logicalOrOperation(f.equal(resetFlag.value, 1n), f.equal(goalFlag.value, 1n)), () => {
    teleportFlag.set(1n)
  }, () => {})
  // ═════════════ 19. 写回自持槽（唯一真值）═══════════════════════════════════════════════
  f.setSkillVariable(S_BX, bx.value)
  f.setSkillVariable(S_BY, by.value)
  f.setSkillVariable(S_BZ, bz.value)
  f.setSkillVariable(S_VX, vx.value)
  f.setSkillVariable(S_VY, vy.value)
  f.setSkillVariable(S_VZ, vz.value)
  f.setSkillVariable(S_WX, wx.value)
  f.setSkillVariable(S_WY, wy.value)
  f.setSkillVariable(S_WZ, wz.value)
  f.setSkillVariable(S_MODE, f.dataTypeConversion(mode.value, 'float'))

  // ═════════════ 20. 回传（S3：静止跳发 + 15 拍心跳；进球额外一条 'G'）═════════════════
  // 心跳不是可选项：kit-listen 的 'B' 处理体里住着 fbc_e 解析、fb_yaw、玩家位置兜底三件事，
  // 完全断发 ⇒ 开局（球静止）解析不到角色实体 ⇒ 踢球死锁。满15拍后在下一个发送拍保时钟。
  const hbV = f.localVariable('int')
  hbV.set(f.dataTypeConversion(f.querySkillVariableValue(S_HB), 'int'))
  const hbNext = f.localVariable('int')
  f.doubleBranch(
    restNow,
    () => {
      f.doubleBranch(
        f.greaterThan(hbV.value, 14n),
        () => { hbNext.set(hbV.value) },
        () => { hbNext.set(f.addition(hbV.value, 1n)) }
      )
    },
    () => { hbNext.set(0n) }
  )
  f.setSkillVariable(S_HB, f.dataTypeConversion(hbNext.value, 'float'))
  f.doubleBranch(
    f.equal(goalFlag.value, 1n),
    () => {
      chanSendState6(
        f,
        KitSignal.kit_state,
        'G',
        tick,
        f.create3dVector(bx.value, by.value, bz.value),
        f.create3dVector(0.0, 0.0, 0.0),
        f.create3dVector(0.0, 0.0, 0.0),
        0n
      )
    },
    () => {}
  )
  const sendPhase = f.localVariable('int')
  const sendDue = f.localVariable('bool')
  sendPhase.set(f.addition(f.dataTypeConversion(f.querySkillVariableValue(S_SEND_PHASE), 'int'), 10n))
  sendDue.set(f.greaterThan(sendPhase.value, 26n))
  f.doubleBranch(sendDue.value, () => { sendPhase.set(f.subtraction(sendPhase.value, 27n)) }, () => {})
  f.setSkillVariable(S_SEND_PHASE, f.dataTypeConversion(sendPhase.value, 'float'))
  // 常规包按2/3拍交错发送；初始化、复位、进球的瞬移标记当拍发布，避免跨拍丢失。
  f.doubleBranch(
    f.logicalOrOperation(
      f.equal(teleportFlag.value, 1n),
      f.logicalAndOperation(
        sendDue.value,
        f.logicalOrOperation(f.logicalNotOperation(restNow), f.logicalOrOperation(warm, f.greaterThan(hbV.value, 14n)))
      )
    ),
    () => {
      chanSendState6(
        f,
        KitSignal.kit_state,
        'B',
        tick,
        f.create3dVector(bx.value, by.value, bz.value),
        f.create3dVector(vx.value, vy.value, vz.value),
        f.create3dVector(wx.value, wy.value, wz.value),
        f.addition(mode.value, f.multiplication(teleportFlag.value, 16n))
      )
      f.setSkillVariable(S_HB, 0.0)
    },
    () => {}
  )

  // ═════════════ 21. 算力载体远距救援（在本拍回传之后，暖机/静止拍同样执行）═══════════
  // 只接受本拍在场角色的真实位置（§3 的 posSrc=1）；服务端镜像/上一拍冻结值不用于移动。
  // 造物三层均无 basicMotion，旧服务端 fb_movex 虽执行却不移动（3513 的 297 个回包位置恒定）。
  // 使用已有位置生效实证的造物原生瞬移，不依赖服务端 B 回包；远距低频时仍须等下一次施放。
  // 支撑高度与朝向取载体当前真值，不重放旧场地的固定 CARRIER_Y。历史证据与复测边界见
  // design/CARRIER-FOLLOW-DESIGN.md；瞬移是否影响施放连续性仍待本轮游戏日志，不能先定谳。
  const followChar = f.localVariable('entity')
  followChar.set(f.getCustomVariable(carrierE, 'fb_follow_char').asType('entity'))
  f.doubleBranch(
    f.queryIfEntityIsOnTheField(followChar.value),
    () => {
      const followPosition = f.localVariable('vec3')
      followPosition.set(f.getEntityLocation(followChar.value))
      const followNow = f.split3dVector(followPosition.value)
      const selfE = f.getSelfEntity()
      const carrierPosition = f.localVariable('vec3')
      carrierPosition.set(f.getEntityLocation(selfE))
      const carrierNow = f.split3dVector(carrierPosition.value)
      const carrierLag = f._3dVectorModuloOperation(f.create3dVector(
        f.subtraction(followNow.xComponent, carrierNow.xComponent),
        0.0,
        f.subtraction(followNow.zComponent, carrierNow.zComponent)
      ))
      f.doubleBranch(
        f.greaterThan(carrierLag, CARRIER_RESCUE_DISTANCE),
        () => {
          f.complexCreationTeleport(
            f.create3dVector(
              f.addition(followNow.xComponent, CARRIER_PLAYER_OFFSET_X),
              carrierNow.yComponent,
              followNow.zComponent
            ),
            f.getEntityRotation(selfE)
          )
        },
        () => {}
      )
    },
    () => {}
  )
})
