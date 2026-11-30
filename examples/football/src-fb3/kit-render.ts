// @status: active (2026-11-29; independent render cadence, explicit reset marker)
// State carrier 1077936163 owns mirrors and timers; display entity 1077936168 owns motion.
// Accepted B packets wake only a sleeping renderer. The renderer alone renews its countdown.
// Target = mirror position + velocity * clamp(receive age + one tick, 0, .45).
// Only initial placement, explicit reset and goals teleport; packet gaps use linear catch-up.
// Linear and rotation devices share duration. Spin axes convert world to local YXZ.
import { g } from 'genshin-ts/runtime/core'
import { float, int } from 'genshin-ts/runtime/value'

import { fbDriveBall } from './fb-composites.js'
import { MovementMode, FixedMotionParameterType } from 'genshin-ts/definitions/enum'

const GRAPH_ID = 1073741828
const GROUND_Y_MIN = 0.25 // 内核物理已保证 y ≥ 0.25；外推下落段压低目标时钳回地面
const VEL_CAP = 45.0 // Catch-up velocity cap; physics itself remains capped at 22m/s.
const EXTRAP_MAX = 0.45 // 外推上限：信号空洞 >0.45s 后目标冻结在 0.45s 外推位
const ALIVE_VEL = 0.08 // 休眠门：镜像速度 ≤ 此值且已到位 ⇒ 渲染休眠
const ALIVE_OFF = 0.25 // 休眠门：|loc − pos| ≤ 此值 ⇒ 已到位
const SPIN_EPS = 0.05 // Below this spin, publish a zero-angle rotation segment.
const BALL_DUR_VAR = 'fb_rdur' // 球实体上的段长参数（秒，2026-11-17 用户口径）
const BALL_DUR_DEFAULT = 0.22 // Overlap the configured 0.18s global countdown.
const FB_CLK = 'fb_clk' // 正计时秒表（接收时刻基准）
const FB_RTICK = 'fb_rtick' // root12 countdown asset; fb_rfreq alone cannot change it.

g
  .server({
    id: GRAPH_ID,
    name: '_GSTS_kitRender',
    // fb_ts/fb_t_srv are diagnostics; reset_seen consumes explicit reset markers.
    variables: {
      fb_ts: new int(0),
      fb_t_srv: new float(0),
      fb_reset_seen: new int(0),
      fb_ppx: new float(0),
      fb_ppy: new float(0),
      fb_ppz: new float(0)
    }
  })
  // kitListen handles state/goal signals once. This graph is mounted on the state
  // and display balls for timer/tab events; a signal listener here doubled B no-ops.
  // ———— 自主节拍：fb_rtick 倒计时到期驱动（B 方案核心）————
  // 事件名勘误（2026-11-17，日志 3480 定谳）：全局计时器（root12 资产 + startGlobalTimer）
  // 到期发的是 whenGlobalTimerIsTriggered；whenTimerIsTriggered 是【图内定时器】
  // （f.timers.setTimeout/setInterval 系）的事件——监听它 30 秒零触发（166 条全是
  // 'G' 空转）。payload: eventSourceEntity/eventSourceGuid/timerName。
  // 不做 timerName 过滤：球实体上唯一发事件的计时器就是 fb_rtick（fb_clk 正计时
  // 不发事件），且主体内已有双层 doubleBranch 嵌套，再包一层会踩 D625 三层嵌套坑。
  .on('whenGlobalTimerIsTriggered', (_evt: any, f: any) => {
    const ball = f.getSelfEntity()
    // Resolve the display ball from its scene GUID at runtime; the state carrier
    // retains parameters and graph mounts but is parked below the pitch.
    const rEnt = f.queryEntityByGuid(1077936168n)
    const rball = f.localVariable('entity')
    rball.set(rEnt)
    // —— 读镜像 + 时钟（多消费点全部物化）——
    const now = f.localVariable('float')
    now.set(f.getCurrentGlobalTimerTime(ball, FB_CLK))
    f.set('fb_ts', f.queryTimestampUtc0())
    f.set('fb_t_srv', now.value)
    const px = f.localVariable('float')
    px.set(f.getCustomVariable(ball, 'fb_rpx').asType('float'))
    const py = f.localVariable('float')
    py.set(f.getCustomVariable(ball, 'fb_rpy').asType('float'))
    const pz = f.localVariable('float')
    pz.set(f.getCustomVariable(ball, 'fb_rpz').asType('float'))
    const vx = f.getCustomVariable(ball, 'fb_rvx').asType('float')
    const vy = f.getCustomVariable(ball, 'fb_rvy').asType('float')
    const vz = f.getCustomVariable(ball, 'fb_rvz').asType('float')
    const sx = f.getCustomVariable(ball, 'fb_rsx').asType('float')
    const sy = f.getCustomVariable(ball, 'fb_rsy').asType('float')
    const sz = f.getCustomVariable(ball, 'fb_rsz').asType('float')
    const tRecv = f.getCustomVariable(ball, 'fb_rtrecv').asType('float')
    const pos = f.create3dVector(px.value, py.value, pz.value)
    const vel = f.localVariable('vec3')
    vel.set(f.create3dVector(vx, vy, vz))
    const spin = f.localVariable('vec3')
    spin.set(f.create3dVector(sx, sy, sz))
    // One physics tick of look-ahead plus bounded receive age.
    const dtRaw = f.addition(f.subtraction(now.value, tRecv), 0.066666667)
    const dt = f.localVariable('float')
    f.doubleBranch(
      f.greaterThan(dtRaw, EXTRAP_MAX),
      () => { dt.set(EXTRAP_MAX) },
      () => {
        f.doubleBranch(
          f.lessThan(dtRaw, 0.0),
          () => { dt.set(0.0) },
          () => { dt.set(dtRaw) }
        )
      }
    )
    const laRaw = f.localVariable('vec3')
    laRaw.set(f._3dVectorAddition(pos, f._3dVectorZoom(vel.value, dt.value)))
    // 外推 y 钳地面之上（老教训③：下落段 vel.y·外推会把目标压到地下）
    const laY = f.localVariable('float')
    f.doubleBranch(
      f.lessThan(f.split3dVector(laRaw.value).yComponent, GROUND_Y_MIN),
      () => { laY.set(GROUND_Y_MIN) },
      () => { laY.set(f.split3dVector(laRaw.value).yComponent) }
    )
    const target = f.localVariable('vec3')
    target.set(f.create3dVector(
      f.split3dVector(laRaw.value).xComponent,
      laY.value,
      f.split3dVector(laRaw.value).zComponent
    ))
    // Segment duration from the state carrier; fall back to 0.22 seconds.
    const durRaw = f.localVariable('float')
    durRaw.set(f.getCustomVariable(ball, BALL_DUR_VAR).asType('float'))
    const dur = f.localVariable('float')
    f.doubleBranch(
      f.logicalAndOperation(f.greaterThan(durRaw.value, 0.04), f.lessThan(durRaw.value, 0.6)),
      () => { dur.set(durRaw.value) },
      () => { dur.set(BALL_DUR_DEFAULT) }
    )
    const loc = f.localVariable('vec3')
    loc.set(f.getEntityLocationAndRotation(rball.value).location)
    const resetTick = f.localVariable('int')
    resetTick.set(f.getCustomVariable(ball, 'fb_reset_tick').asType('int'))
    f.doubleBranch(
      f.greaterThan(resetTick.value, f.get('fb_reset_seen')),
      () => {
        // InstantMovement（v2 fbTeleport 同款）：lockRotation=true 保留朝向；
        // 本分支不发旋转设备，与 §10 定点器+旋转冲突无关。
        f.activateFixedPointMotionDevice(
          rball.value,
          'fb_movex',
          MovementMode.InstantMovement,
          0.0,
          target.value,
          f.create3dVector(0.0, 0.0, 0.0),
          true,
          FixedMotionParameterType.FixedSpeed,
          dur.value
        )
      },
      () => {
        // —— 常态：插值追赶 —— 速度=(目标−当前)/段长，VEL_CAP 兜底（飞行空洞后
        // Packet gaps catch up with bounded velocity, without a distance-based teleport.
        const velRaw2 = f._3dVectorZoom(
          f._3dVectorSubtraction(target.value, loc.value),
          f.division(1.0, dur.value)
        )
        const velLen = f._3dVectorModuloOperation(velRaw2)
        const velScale = f.localVariable('float')
        f.doubleBranch(
          f.greaterThan(velLen, VEL_CAP),
          () => { velScale.set(f.division(VEL_CAP, velLen)) },
          () => { velScale.set(1.0) }
        )
        const velCmd = f._3dVectorZoom(velRaw2, velScale.value)
        f.callComposite(fbDriveBall, {
          ball: rball.value,
          dur: dur.value,
          vel: velCmd,
          spin: spin.value,
          spinEps: new float(SPIN_EPS)
        })
      }
    )
    // Moving or not yet at rest: renew the countdown; otherwise sleep until B wakes it.
    const velAbs = f._3dVectorModuloOperation(vel.value)
    const off = f._3dVectorModuloOperation(f._3dVectorSubtraction(pos, loc.value))
    f.doubleBranch(
      f.logicalOrOperation(f.greaterThan(velAbs, ALIVE_VEL), f.greaterThan(off, ALIVE_OFF)),
      () => { f.startGlobalTimer(ball, FB_RTICK) },
      () => { f.setCustomVariable(ball, 'fb_render_active', 0n, false) }
    )
    f.set('fb_reset_seen', resetTick.value)
    // Previous mirror position retained for diagnostics.
    f.set('fb_ppx', px.value)
    f.set('fb_ppy', py.value)
    f.set('fb_ppz', pz.value)
  })
  // ———— 选项卡选中：锁存「活的玩家角色实体」（内核算玩家速度/瞄准的精准通道）————
  // whenTabIsSelected 的 selectorEntity = 玩家当前操作的真角色（比 kit-listen 的
  // 解析链更准：多角色/换人时解析链的 [0] 可能不是当前角色）。
  .on('whenTabIsSelected', (evt: any, f: any) => {
    const carrier = f.queryEntityByGuid(1082130445n)
    const player = f.getPlayerEntityToWhichTheCharacterBelongs(evt.selectorEntity)
    const pid = f.getCustomVariable(player, 'fb_pid').asType('int')
    f.doubleBranch(f.equal(pid, 1n), () => {
      f.setCustomVariable(carrier, 'fbc_e', evt.selectorEntity, false)
    }, () => {
      f.doubleBranch(f.equal(pid, 2n), () => { f.setCustomVariable(carrier, 'fb_char2_e', evt.selectorEntity, false) }, () => {})
    })
  })
