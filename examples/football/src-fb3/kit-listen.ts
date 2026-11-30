// @status: active (2026-11-29; ordered mirror relay and independent player mailboxes)
// Client kernel remains the only physics authority. This graph binds two stable seats,
// accepts increasing B tick numbers, mirrors state and wakes a sleeping renderer.
// Keys 1..6 publish to the sending player; panel keys never enter the kick mailbox.
import { g } from 'genshin-ts/runtime/core'
import { fbMirrorBall, fbWritePlayerPos } from './fb-composites.js'
import { KitSignal } from './signals.js'
import { bindPlayers, inputPlayer } from './players.js'

// B 方案（2026-11-14 定谳「到达抖动是真凶」后用户裁决）：渲染图自主节拍（fb_rtick
// 倒计时驱动），本图每拍 'B' 只做**数据落地 + 渲染时钟续命**：
//   · 镜像 11 写进球实体（fbMirrorBall）——渲染图只读变量，与到达抖动解耦；
//   · 只在休眠时唤醒；连续到包不得重置渲染倒计时，渲染图自行续拍。
const BALL_GUID = 1077936163n

const graph = g
  .server({
    id: 1073741826, // 真值：assets:node-graphs create 分配（20000 服务端图）
    name: '_GSTS_kitListen'
  })
  // ———— 实体创建时登记角色实体（用户 2026-10-31 提议：创建时把角色实体写入变量）————
  // 官方语义（events-payload.ts:220-238）：whenEntityIsCreated「所有类型实体均可触发；关卡实体、
  // 角色实体和玩家实体会在**进入关卡时**触发」⇒ 角色一进关就登记，不必等第一拍 'B'。
  // 注：服务端图挂在常驻实体（载体）上；角色是运行时生成的、挂不上图，但事件本身覆盖角色实体。
  .on('whenEntityIsCreated', (_evt: any, f: any) => {
    const owner = f.getSelfEntity()
    bindPlayers(f, owner)
    f.doubleBranch(f.equal(_evt.eventSourceEntity, owner), () => {
      // One low-frequency timer owned by this carrier; ends with its scene lifetime.
      f.startTimer(owner, 'fb_roster', true, [1.0])
    }, () => {})
  })
  .on('whenTimerIsTriggered', (evt: any, f: any) => {
    f.doubleBranch(f.equal(evt.timerName, 'fb_roster'), () => {
      bindPlayers(f, f.getSelfEntity())
    }, () => {})
  })
  .onSignal(KitSignal.kit_state, (evt: any, f: any) => {
    f.doubleBranch(
      f.logicalAndOperation(f.equal(evt.params.tag, 'B'), f.greaterThan(evt.params.tick, f.getCustomVariable(f.queryEntityByGuid(BALL_GUID), 'fb_rtick').asType('int'))),
      () => {
        const owner = f.getSelfEntity()
        const activeChar = f.localVariable('entity')
        activeChar.set(f.getCustomVariable(owner, 'fbc_e').asType('entity'))
        f.doubleBranch(f.queryIfEntityIsOnTheField(activeChar.value), () => {
          f.callComposite(fbWritePlayerPos, { owner, char: activeChar.value, tick: evt.params.tick })
        }, () => {})
        // ———— B 方案：球状态镜像 + 渲染时钟续命（2026-11-14）————
        const ballE = f.queryEntityByGuid(BALL_GUID)
        const tRecv = f.getCurrentGlobalTimerTime(ballE, 'fb_clk')
        f.callComposite(fbMirrorBall, {
          ball: ballE,
          tick: evt.params.tick,
          pos: evt.params.pos,
          vel: evt.params.vel,
          spin: evt.params.spin,
          tRecv
        })
        f.doubleBranch(f.greaterThanOrEqualTo(evt.params.state, 16n), () => {
          f.setCustomVariable(ballE, 'fb_reset_tick', evt.params.tick, false)
        }, () => {})
        // Only wake a sleeping renderer. Restarting the countdown on every 15Hz
        // packet starves its 0.12s expiry and produces bursty render segments.
        f.doubleBranch(
          f.equal(f.getCustomVariable(ballE, 'fb_render_active').asType('int'), 0n),
          () => {
            f.setCustomVariable(ballE, 'fb_render_active', 1n, false)
            f.startGlobalTimer(ballE, 'fb_rtick')
          },
          () => {}
        )
        // 载体远距救援在客户端施放末尾执行，不依赖本信号回包。
        // 整链通判据：日志里出现一次 kit-listener-armed + 至少一条 kit-p1
        f.doubleBranch(
          f.equal(evt.params.tick, 1n),
          () => { print('kit-listener-armed') },
          () => {
            f.doubleBranch(
              f.equal(evt.params.tick, 3n),
              () => { print('kit-p1') },
              () => {}
            )
          }
        )
      },
      () => {
        f.doubleBranch(f.equal(evt.params.tag, 'G'), () => { print('fb-goal') }, () => {})
      }
    )
  })
  // ——— Lua 输入桥（fb-input.lua → fb_input(key, state)）———
  //   key>0：真按键 ⇒ fb_seq 自增 + fb_key 保真（客户端比较序号判新输入，天然去重）
  //   key=0：心跳 ⇒ 只打点（**不得**自增 fb_seq，否则会被当成一次真按键）
  //   key=-100：定向席位推送的客户端回执；-101/-102只用于服务端施力回复
  .onSignal(KitSignal.fb_input, (evt: any, f: any) => {
    const owner = f.getSelfEntity()
    const key = evt.params.key
    f.doubleBranch(f.equal(key, -100n), () => {
      f.doubleBranch(f.equal(evt.params.state, 1n), () => { print('fb-seat1-ack') }, () => {
        f.doubleBranch(f.equal(evt.params.state, 2n), () => { print('fb-seat2-ack') }, () => {})
      })
    }, () => {})
    f.doubleBranch(
      f.logicalAndOperation(f.greaterThan(key, 0n), f.lessThanOrEqualTo(key, 6n)),
      () => {
        const player = inputPlayer(f, evt.params.state)
        f.doubleBranch(f.queryIfEntityIsOnTheField(player), () => {
        const seq = f.addition(f.getCustomVariable(player, 'fb_seq').asType('int'), 1n)
        f.setCustomVariable(player, 'fb_key', key, false)
        // Publish last so the key and sequence form one mailbox transaction.
        f.setCustomVariable(player, 'fb_seq', seq, false)
        // 按键打点：**多分支**（官方 multipleBranches，控制表达式支持 int/str）——
        // 串 6 个 doubleBranch 要 12 个节点，多分支只要 1 个节点 + 6 个 print
        f.multipleBranches(key, {
          1: () => { print('fb-k1') },
          2: () => { print('fb-k2') },
          3: () => { print('fb-k3') },
          4: () => { print('fb-k4') },
          5: () => { print('fb-k5') },
          6: () => { print('fb-k6') },
          default: () => {}
        })
        }, () => {})
      },
      () => {
        f.doubleBranch(
          f.equal(key, 0n),
          () => {
            // Lua 初始化时玩家已进入关卡，重申常驻配置，覆盖载体先于玩家创建的时序。
            bindPlayers(f, owner)
            // 心跳自检码：state<100 = 成功注册的键数；state>=100 = 100+HUD 控件命中数
            const st = evt.params.state
            f.doubleBranch(
              f.lessThan(st, 100n),
              () => {
                f.doubleBranch(f.greaterThanOrEqualTo(st, 6n), () => { print('fb-hb-keys6') }, () => {
                  f.doubleBranch(f.greaterThanOrEqualTo(st, 1n), () => { print('fb-hb-keys-partial') }, () => { print('fb-hb-keys0') })
                })
              },
              () => {
                const hud = f.subtraction(st, 100n)
                f.doubleBranch(
                  f.greaterThanOrEqualTo(hud, 11n),
                  () => { print('fb-hb-hud11') },
                  () => {
                    f.doubleBranch(
                      f.greaterThanOrEqualTo(hud, 1n),
                      () => { print('fb-hb-hud-partial') },
                      () => { print('fb-hb-hud0') }
                    )
                  }
                )
              }
            )
          },
          () => {}
        )
      }
    )
  })

export default graph
