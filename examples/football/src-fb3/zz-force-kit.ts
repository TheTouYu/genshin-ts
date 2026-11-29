// @status: 力输入套件服务端图（设计=design/FORCE-KIT-DESIGN.md，2026-11-17）
// zz-force-kit.ts —— 服务端图：Lua 面板/键盘 → fb_input → 镜像 (x,y,z,s) 维护 + 键 7 施力。
//
// 键位（见设计 §2；与 kitListen(1-6)/aimPanel(10,23-28) 无冲突）：
//   31/32 = x −/+     33/34 = y −/+     35/36 = z −/+     37/38 = s −/+
//   39 = 步进循环（fb_kstep int：0=×0.1, 1=×1, 2=×10）
//   41-45 = 预设 P1推射(1,0,0,1) P2抽射(1,0.5,0,1.6) P3吊射(0.5,1.2,0,1)
//                      P4短传(1,0.1,0,1.2) P5弧线(1,0.25,0.7,1.4)
//   7 = 施力（读镜像 + 玩家位 fbvx/fbvz + 球位 fb_rpx/fb_rpz → 世界系力 → fb_f_seq 脉冲）
//   8 = 清力（fb_fx/fy/fz 归零，不脉冲）    9 = 镜像复位 (1,0,0,1) 步进×1
//
// 量纲（设计 §1）：Δv = (FORCE_PULSE_TICKS × 有效 fb_dt) × F_net。
//   1 单位 x/z·s=1 ⇒ 10 m/s；1 单位 y·s=1 ⇒ 5 m/s 净上（接触/阻力/限速前）。
//   施力前读球参数，按内核同源有效范围回退；不再假定 dt=0.04、g=9.8。
//   此图只发布玩家的净施力；重力由唯一内核统一处理，双人同时施力也只补偿一次。
// ⚠️ clamp（x/y/z ±100，s 0.1~10）必须与 fb-input.lua 的 FK 镜像完全一致（aimPanel 漂移教训）。
import { g } from 'genshin-ts/runtime/core'
import { entityLiteral } from 'genshin-ts/runtime/value'
import { inputPlayer } from './players.js'

import { KitSignal } from './signals.js'
import { DT_DEFAULT, DT_MAX, DT_MIN, FORCE_PULSE_TICKS } from './physics-step.js'

const BALL = 1077936163n

// 面板输入的目标速度增量；加速度由本次脉冲模拟时长反算。
const H_DELTA_V = 10.0
const V_DELTA_V = 5.0

// 镜像硬边界（与 Lua 一致）
const XYZ_LIM = 100.0
const S_MIN = 0.1
const S_MAX = 10.0

function clampSet(f: any, name: string, raw: any, lo: number, hi: number): void {
  const c = f.get('fb_actor')
  const clamped = f.localVariable('float')
  f.doubleBranch(
    f.lessThan(raw, lo),
    () => { clamped.set(lo) },
    () => {
      f.doubleBranch(
        f.greaterThan(raw, hi),
        () => { clamped.set(hi) },
        () => { clamped.set(raw) }
      )
    }
  )
  f.setCustomVariable(c, name, clamped.value, false)
}

function getF(f: any, name: string): any {
  return f.getCustomVariable(f.get('fb_actor'), name).asType('float')
}

// 当前步进值（fb_kstep int → 0.1/1/10；int 等值比较用 lessThan 链避免等值节点缺口）
function stepVal(f: any): any {
  const ks = f.getCustomVariable(f.get('fb_actor'), 'fb_kstep').asType('int')
  const out = f.localVariable('float')
  f.doubleBranch(
    f.lessThan(ks, 1n),
    () => { out.set(0.1) },
    () => {
      f.doubleBranch(
        f.lessThan(ks, 2n),
        () => { out.set(1.0) },
        () => { out.set(10.0) }
      )
    }
  )
  return out.value
}

// 带步进的镜像加减（sign=±1）
function bumpStep(f: any, name: string, sign: number, lo: number, hi: number): void {
  clampSet(f, name, f.addition(getF(f, name), f.multiplication(stepVal(f), sign)), lo, hi)
}

function writeForce(f: any, fx: any, fy: any, fz: any): void {
  const c = f.get('fb_actor')
  f.setCustomVariable(c, 'fb_fx', fx, false)
  f.setCustomVariable(c, 'fb_fy', fy, false)
  f.setCustomVariable(c, 'fb_fz', fz, false)
}

// 脉冲：写力 + 自增序号（内核靠序号变化开 3 拍窗口）
function pulse(f: any, fx: any, fy: any, fz: any): void {
  writeForce(f, fx, fy, fz)
  const c = f.get('fb_actor')
  const seq = f.getCustomVariable(c, 'fb_f_seq').asType('int')
  f.setCustomVariable(c, 'fb_f_seq', f.addition(seq, 1n), false)
}

function setKit(f: any, x: number, y: number, z: number, s: number): void {
  const c = f.get('fb_actor')
  f.setCustomVariable(c, 'fb_kx', x, false)
  f.setCustomVariable(c, 'fb_ky', y, false)
  f.setCustomVariable(c, 'fb_kz', z, false)
  f.setCustomVariable(c, 'fb_ks', s, false)
}

// 键 7：连线单位向量语义施力（设计 §1）
//   û = normalize(球位−玩家位) 水平；ŝ = (−dz, dx)/len（z>0=连线左侧，设计 §9 复测项）
function applyForce(f: any): any {
  const applied = f.localVariable('bool')
  applied.set(false)
  const ball = f.queryEntityByGuid(BALL)
  const chars = f.getAllCharacterEntitiesOfSpecifiedPlayer(f.get('fb_actor'))
  f.doubleBranch(f.greaterThan(f.getListLength(chars), 0n), () => {
  const char = f.getCorrespondingValueFromList(chars, 0n)
  const location = f.localVariable('vec3')
  location.set(f.getEntityLocationAndRotation(char).location)
  const components = f.split3dVector(location.value)
  const dx = f.subtraction(f.getCustomVariable(ball, 'fb_rpx').asType('float'), components.xComponent)
  const dz = f.subtraction(f.getCustomVariable(ball, 'fb_rpz').asType('float'), components.zComponent)
  const len = f._3dVectorModuloOperation(f.create3dVector(dx, 0.0, dz))
  f.doubleBranch(
    f.lessThan(len, 0.05),
    () => { /* 球贴脚：方向无意义，跳过（防御） */ },
    () => {
      const dtRaw = f.getCustomVariable(ball, 'fb_dt').asType('float')
      const dt = f.localVariable('float')
      f.doubleBranch(
        f.logicalAndOperation(f.greaterThan(dtRaw, DT_MIN), f.lessThan(dtRaw, DT_MAX)),
        () => { dt.set(dtRaw) },
        () => { dt.set(DT_DEFAULT) }
      )
      const pulseDuration = f.multiplication(dt.value, Number(FORCE_PULSE_TICKS))
      const hScale = f.localVariable('float')
      hScale.set(f.division(H_DELTA_V, pulseDuration))
      const vScale = f.division(V_DELTA_V, pulseDuration)
      const ux = f.division(dx, len)
      const uz = f.division(dz, len)
      const sx = f.division(f.multiplication(dz, -1.0), len)
      const sz = f.division(dx, len)
      const kx = getF(f, 'fb_kx')
      const ky = getF(f, 'fb_ky')
      const kz = getF(f, 'fb_kz')
      const ks = getF(f, 'fb_ks')
      const fwdX = f.multiplication(kx, ux)
      const fwdZ = f.multiplication(kx, uz)
      const sideX = f.multiplication(kz, sx)
      const sideZ = f.multiplication(kz, sz)
      const fx = f.multiplication(hScale.value, f.multiplication(ks, f.addition(fwdX, sideX)))
      const fz = f.multiplication(hScale.value, f.multiplication(ks, f.addition(fwdZ, sideZ)))
      const fy = f.multiplication(vScale, f.multiplication(ky, ks))
      pulse(f, fx, fy, fz)
      applied.set(true)
    }
  )
  }, () => {})
  return applied.value
}

g.server({ id: 1073741835, name: '_GSTS_forceKit', variables: { fb_actor: new entityLiteral(0) } })
  .onSignal(KitSignal.fb_input, (evt: any, f: any) => {
    f.set('fb_actor', inputPlayer(f, evt.params.state))
    f.doubleBranch(f.queryIfEntityIsOnTheField(f.get('fb_actor')), () => {
    const k = evt.params.key
    f.multipleBranches(k, {
      31: () => { bumpStep(f, 'fb_kx', -1.0, -XYZ_LIM, XYZ_LIM) },
      32: () => { bumpStep(f, 'fb_kx', 1.0, -XYZ_LIM, XYZ_LIM) },
      33: () => { bumpStep(f, 'fb_ky', -1.0, -XYZ_LIM, XYZ_LIM) },
      34: () => { bumpStep(f, 'fb_ky', 1.0, -XYZ_LIM, XYZ_LIM) },
      35: () => { bumpStep(f, 'fb_kz', -1.0, -XYZ_LIM, XYZ_LIM) },
      36: () => { bumpStep(f, 'fb_kz', 1.0, -XYZ_LIM, XYZ_LIM) },
      37: () => { bumpStep(f, 'fb_ks', -1.0, S_MIN, S_MAX) },
      38: () => { bumpStep(f, 'fb_ks', 1.0, S_MIN, S_MAX) },
      39: () => {
        const c = f.get('fb_actor')
        const ks = f.getCustomVariable(c, 'fb_kstep').asType('int')
        // 注意：f.lessThan 返回节点引脚不是 boolean，禁用 JS 三元（恒真）——必须 doubleBranch
        f.doubleBranch(
          f.lessThan(ks, 2n),
          () => { f.setCustomVariable(c, 'fb_kstep', f.addition(ks, 1n), false) },
          () => { f.setCustomVariable(c, 'fb_kstep', 0n, false) }
        )
      },
      41: () => { setKit(f, 1.0, 0.0, 0.0, 1.0) },
      42: () => { setKit(f, 1.0, 0.5, 0.0, 1.6) },
      43: () => { setKit(f, 0.5, 1.2, 0.0, 1.0) },
      44: () => { setKit(f, 1.0, 0.1, 0.0, 1.2) },
      45: () => { setKit(f, 1.0, 0.25, 0.7, 1.4) },
      7: () => { applyForce(f) },
      8: () => { writeForce(f, 0.0, 0.0, 0.0) },
      9: () => {
        setKit(f, 1.0, 0.0, 0.0, 1.0)
        f.setCustomVariable(f.get('fb_actor'), 'fb_kstep', 1n, false)
      },
      default: () => {}
    })
    }, () => {})
  })
  .onSignal(KitSignal.fb_force, (evt: any, f: any) => {
    f.set('fb_actor', inputPlayer(f, evt.params.seat))
    const c = f.get('fb_actor')
    f.doubleBranch(f.queryIfEntityIsOnTheField(c), () => {
      const last = f.getCustomVariable(c, 'fb_force_req').asType('int')
      f.doubleBranch(f.greaterThan(evt.params.request, last), () => {
        // One typed message carries the complete displayed tuple; no dependence
        // on earlier +/- messages arriving or matching a stale server mirror.
        clampSet(f, 'fb_kx', evt.params.x, -XYZ_LIM, XYZ_LIM)
        clampSet(f, 'fb_ky', evt.params.y, -XYZ_LIM, XYZ_LIM)
        clampSet(f, 'fb_kz', evt.params.z, -XYZ_LIM, XYZ_LIM)
        clampSet(f, 'fb_ks', evt.params.scale, S_MIN, S_MAX)
        f.setCustomVariable(c, 'fb_force_ok', 0n, false)
        const applied = applyForce(f)
        f.doubleBranch(applied, () => { f.setCustomVariable(c, 'fb_force_ok', 1n, false) }, () => {})
        f.setCustomVariable(c, 'fb_force_req', evt.params.request, false)
      }, () => {})
      f.doubleBranch(f.equal(evt.params.request, f.getCustomVariable(c, 'fb_force_req').asType('int')), () => {
        f.doubleBranch(f.equal(f.getCustomVariable(c, 'fb_force_ok').asType('int'), 1n), () => {
          f.sendSignalToClientScript(KitSignal.fb_input, c, -101n, evt.params.request)
        }, () => {
          f.sendSignalToClientScript(KitSignal.fb_input, c, -102n, evt.params.request)
        })
      }, () => {})
    }, () => {})
  })
