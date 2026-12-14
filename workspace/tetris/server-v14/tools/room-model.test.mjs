#!/usr/bin/env node
// server-v14/tools/room-model.test.mjs —— task-8 语义白盒参考模型（纯 JS，不执行节点图）
// 与 src/graph.ts / src/run.ts / shared/room.ts 同规则：
//   选队/选职责：PICK 写 modeVote/teamPref/rolePref；START 按 arrange（teamPref 分队 + rolePref 排位，
//   同优先级取 pid 小者，auto 填剩余，溢出偏好排 auto 后）生成 ord；ord 是权威座次。
//   掉线/离场：只移除本人并压缩 ord，保留其余相对座次，不重排；队伍/职责按 ord 推导（与客户端一致）。
//   B 图：按 ord 推导 part/team1(前 n1)/角色；MARK 同队过滤按 ord；38 教学验收（单机 solo / 多人 SETTLE）。
//   出箱：66/64/65 三类独立槽（model 用 qR/qI/qE 模拟），同拍不互相覆盖。
// 局限：规格回归，不等同真实节点图运行。
const ST = { NONE: 0, VOTE: 1, PLAY: 2, RUN: 3, SETTLE: 4 }
const TO = { NONE: 0, PLAY: 1, HOST: 2, SHORT: 3 }
const K = { HELLO: 40, ACT: 41, OPEN: 42, JOIN: 43, LEAVE: 44, INVITE: 45, INV_RESP: 46, PICK: 47, READY: 48, START: 49, RESTART: 50, BACK: 51, NEXT: 52, GUIDE: 38, END: 20, INPUT: 30, RESYNC: 31, STATE: 32, FULL: 33, MARK: 53, EMOTE: 54 }
const bit = (pid) => 1 << (pid - 1)
const has = (m, pid) => ((m >> (pid - 1)) & 1) === 1
const bits = (m) => { const out = []; for (let p = 1; p <= 16; p++) if (has(m, p)) out.push(p); return out }

// 与 shared/room.ts arrangePlayers 同规则（团队/角色判定只用 pid 升序遍历 + 团队掩码，与当前 ord 顺序无关）
function arrangeServer(players, mode, picks) {
  const ps = [...players].sort((a, b) => a - b)
  const n = ps.length
  const n1 = mode === 1 ? (n < 2 ? n : Math.floor(n / 2)) : n
  const n2 = n - n1
  const pref = (p, k) => ((picks[p] || {})[k] || 0)
  const t1 = new Set(), t2 = new Set()
  let c1 = 0, c2 = 0
  if (mode === 0) { for (const p of ps) t1.add(p) } else {
    for (const p of ps) if (pref(p, 'team') === 1) { if (c1 < n1) { t1.add(p); c1++ } else { t2.add(p); c2++ } }
    for (const p of ps) if (pref(p, 'team') === 2) { if (c2 < n2) { t2.add(p); c2++ } else { t1.add(p); c1++ } }
    for (const p of ps) if (pref(p, 'team') === 0) { if (c1 < n1) { t1.add(p); c1++ } else { t2.add(p); c2++ } }
  }
  const ord = new Array(n); const placed = new Set()
  for (let s = 0; s < n; s++) {
    const team1 = s < n1
    const base = team1 ? 0 : n1
    const m = team1 ? n1 : n2
    const r = s - base
    const anyOk = (m % 2 === 1) && (r === m - 1)
    const slotPref = (r % 2 === 0) ? 1 : 2
    const tset = team1 ? t1 : t2
    const members = bits([...tset].reduce((mm, p) => mm | bit(p), 0))
    let sel = 0, selRank = 0
    for (const pid of members) {
      if (placed.has(pid)) continue
      const rp = pref(pid, 'role')
      const hit = anyOk || rp === slotPref
      const rank = hit ? 3 : (rp === 0 ? 2 : 1)
      if (rank > selRank) { sel = pid; selRank = rank }
    }
    ord[s] = sel; placed.add(sel)
  }
  return ord
}
// 由 ord 推导队伍/职责（与 B 图/客户端同源）
function derive(ord, mode) {
  const n = ord.length
  const n1 = mode === 1 ? (n < 2 ? n : Math.floor(n / 2)) : n
  const team1 = new Set(ord.slice(0, n1))
  const by = {}
  ord.forEach((pid, i) => {
    const t1 = mode === 0 || i < n1
    const m = mode === 0 ? n : (t1 ? n1 : n - n1)
    const r = mode === 0 ? i : (t1 ? i : i - n1)
    const role = (m % 2 === 1 && r === m - 1) ? 1 : (r % 2 === 0 ? 2 : 4)
    by[pid] = { team: t1 ? 1 : 2, role, index: i }
  })
  return { team1, by, n1 }
}

class Room {
  constructor() {
    this.online = new Set()
    this.solo = 0; this.part = 0; this.spec = 0
    this.ord = []
    this.matchId = 0; this.round = 0; this.stage = ST.NONE; this.mode = 0; this.host = 0
    this.left = 0; this.timeout = TO.NONE; this.lastMatchId = 0; this.lastTeam = 0
    this.ready = 0; this.restart = 0; this.back = 0; this.nextRound = 0; this.pendingJoin = 0
    this.picks = {}          // pid -> {vote:0 coop/1 pvp/2 none, team:0/1/2, role:0/1/2}
    this.invites = new Map() // id -> {id, from, tgt, ttl}
    this.qR = null; this.qI = null; this.qE = null  // 三类独立出箱槽
    this.sent = []           // 本 tick 发出的包
    this.route = []          // B 图转发
    this.granted = []
    this.ach = new Map()
    this.out = []
  }
  players() { return [...this.ord] }
  n() { return this.ord.length }
  derive() { return derive(this.ord, this.mode) }
  reject(pid, req, reason) { this.qR = { to: [pid], from: 0, kind: 66, a: req, b: reason, c: this.matchId, d: 0 } }
  emit65(targets, id, status, by, g) { this.qE = { to: targets, from: 0, kind: 65, a: id, b: status, c: by, g } }
  recv(pid, kind, a = 0, b = 0, c = 0, d = 0, e = 0, f = 0, g = 0, seq = 0) {
    if (!this.online.has(pid)) return
    const isB = (kind >= 30 && kind <= 36) || kind === 20 || kind === 53 || kind === 54 || kind === 40 || kind === 38
    if (isB) {
      this.routeB(pid, kind, a, b, c, d, e, f, g, seq)
      if (kind !== 20) return   // 20 同时走 A 的 RUN→SETTLE
    }
    const n = this.n()
    if (kind === K.ACT) {
      if (a === 0) this.solo &= ~bit(pid)
      else if (!has(this.part, pid) && !has(this.spec, pid)) this.solo |= bit(pid)
      return
    }
    if (kind === K.OPEN) {
      if (this.matchId > 0) { this.reject(pid, 42, 1); return }
      const nm = this.lastMatchId + 1 > 31 ? 1 : this.lastMatchId + 1
      this.lastMatchId = nm; this.matchId = nm; this.round = 1; this.stage = ST.VOTE
      this.mode = a === 1 ? 1 : 0; this.host = pid; this.left = 0; this.timeout = 0
      this.part = bit(pid); this.spec = 0; this.solo &= ~bit(pid); this.ord = [pid]
      this.ready = this.restart = this.back = this.nextRound = this.pendingJoin = 0
      this.picks = {}
      return
    }
    if (kind === K.JOIN) {
      if (this.matchId === 0 || (a !== 0 && a !== this.matchId)) { this.reject(pid, 43, 2); return }
      this.solo &= ~bit(pid)
      if (b === 1) { if (!has(this.part, pid)) this.spec |= bit(pid); return }
      if (has(this.part, pid)) return
      if (this.stage === ST.VOTE) {
        if (this.n() >= 8) { this.reject(pid, 43, 5); return }
        this.spec &= ~bit(pid); this.pendingJoin &= ~bit(pid)
        this.part |= bit(pid); this.ord.push(pid)
      } else if (this.stage === ST.PLAY || this.stage === ST.RUN || this.stage === ST.SETTLE) {
        this.spec |= bit(pid); this.pendingJoin |= bit(pid)
      }
      return
    }
    if (kind === K.LEAVE) {
      if (this.matchId > 0 && (a === 0 || a === this.matchId)) {
        // 下一拍 tick 统一离场（见 tick）
        this._leaveBit = (this._leaveBit || 0) | bit(pid)
      }
      return
    }
    if (kind === K.INVITE) {
      const id = e
      if (a === 1 && b === pid) { this.reject(pid, 45, 10); return }
      let tgt = 0
      if (a === 0) for (const p of this.online) if (p !== pid) tgt |= bit(p)
      else if (a === 1) { if (this.online.has(b) && b !== pid) tgt = bit(b) }
      else if (a === 2) { tgt = this.lastTeam & ~bit(pid); for (const p of bits(tgt)) if (!this.online.has(p)) tgt &= ~bit(p) }
      else if (a === 3) tgt = this.spec & ~bit(pid)
      if (id < 1 || id > 15 || this.invites.has(id) || this.invites.size >= 3 || tgt === 0) { this.reject(pid, 45, 10); return }
      this.invites.set(id, { id, from: pid, tgt, ttl: 20 })
      this.qI = { to: bits(tgt), from: pid, kind: 64, a: id, b: pid, c: d, d: this.matchId, e: 20, f: a, g: a === 1 ? b : 0 }
      return
    }
    if (kind === K.INV_RESP) {
      const inv = this.invites.get(a)
      if (!inv) { this.reject(pid, 46, 7); return }
      if (b === 3) {
        if (pid !== inv.from) { this.reject(pid, 46, 10); return }
        const rem = inv.tgt; this.invites.delete(a)
        if (rem) this.emit65(bits(rem), a, 3, pid, 1)
        return
      }
      if (!has(inv.tgt, pid)) { this.reject(pid, 46, 10); return }
      const nt = inv.tgt & ~bit(pid)
      if (nt === 0) this.invites.delete(a); else inv.tgt = nt
      this.emit65(bits(bit(inv.from) | bit(pid)), a, b === 0 ? 1 : 2, pid, nt === 0 ? 1 : 0)
      if (b === 1) {
        this.solo &= ~bit(pid)
        if (this.matchId > 0) {
          if (this.stage === ST.VOTE && !has(this.part, pid) && this.n() < 8) {
            this.spec &= ~bit(pid); this.pendingJoin &= ~bit(pid)
            this.part |= bit(pid); this.ord.push(pid)
          } else if (!has(this.part, pid)) { this.spec |= bit(pid); this.pendingJoin |= bit(pid) }
        }
      } else if (b === 2 && !has(this.solo, pid)) this.pendingJoin |= bit(pid)
      return
    }
    if (kind === K.PICK) {
      if (this.matchId === 0 || this.stage !== ST.VOTE || a !== this.matchId || e !== this.round || !has(this.part, pid)) return
      const pv = this.picks[pid] || { vote: 2, team: 0, role: 0 }
      pv.vote = b === 0 ? 0 : b === 1 ? 1 : 2
      pv.team = (c >= 1 && c <= 2) ? c : 0
      pv.role = (d >= 1 && d <= 2) ? d : 0
      this.picks[pid] = pv
      return
    }
    if (kind === K.READY) {
      if (this.matchId === 0 || this.stage !== ST.PLAY || a !== this.matchId || c !== this.round || !has(this.part, pid)) return
      if (b === 1) this.ready |= bit(pid); else this.ready &= ~bit(pid)
      if (this.part !== 0 && this.n() >= 2 && (this.ready & this.part) === this.part) { this.stage = ST.RUN; this.left = 0 }
      return
    }
    if (kind === K.START) {
      if (this.matchId === 0 || this.stage !== ST.VOTE || pid !== this.host) return
      this.mergePending(false)
      if (this.n() < 2) return
      let c = 0, p = 0
      for (const x of this.players()) { const v = (this.picks[x] || {}).vote; if (v === 0) c++; else if (v === 1) p++ }
      if (c + p > 0) this.mode = p > c ? 1 : 0
      this.ord = arrangeServer(this.players(), this.mode, this.picks)
      this.stage = ST.PLAY; this.left = 60; this.ready = 0; this.restart = 0; this.back = 0; this.timeout = 0
      return
    }
    if (kind === K.RESTART) {
      if (this.matchId === 0 || this.stage !== ST.SETTLE || a !== this.matchId || c !== this.round || !has(this.part, pid)) return
      if (b === 1) { this.back &= ~bit(pid); this.restart |= bit(pid) } else this.restart &= ~bit(pid)
      if (this.part !== 0 && (this.restart & this.part) === this.part) {
        this.mergePending(true)
        if (this.n() >= 2) {
          this.round = this.round + 1 > 31 ? 1 : this.round + 1
          this.stage = ST.PLAY; this.left = 60; this.ready = 0; this.restart = 0; this.back = 0; this.timeout = 0
        }
      }
      return
    }
    if (kind === K.BACK) {
      if (this.matchId === 0 || this.stage < ST.PLAY || a !== this.matchId || c !== this.round || !has(this.part, pid)) return
      if (b === 1) { this.restart &= ~bit(pid); this.back |= bit(pid) } else this.back &= ~bit(pid)
      const agree = bits(this.back).filter((x) => has(this.part, x)).length
      if (this.n() > 0 && agree * 2 > this.n()) this.dissolve()
      return
    }
    if (kind === K.NEXT) {
      if (this.matchId === 0 || (b !== 0 && b !== this.matchId) || c !== this.round || has(this.part, pid)) return
      if (a === 1) this.nextRound |= bit(pid); else this.nextRound &= ~bit(pid)
      return
    }
    if (kind === K.END) {
      if (this.stage === ST.RUN && a === this.matchId && b === this.round && pid === this.host) {
        this.stage = ST.SETTLE; this.left = 0; this.timeout = 0; this.restart = 0; this.back = 0
      }
      return
    }
  }
  leaveP(pid) {
    const wasHost = this.host === pid
    this.part &= ~bit(pid); this.ord = this.ord.filter((p) => p !== pid)
    this.ready &= ~bit(pid); this.restart &= ~bit(pid); this.back &= ~bit(pid)
    if (this.part === 0) { this.dissolve(); return }
    if (wasHost) this.host = this.players()[0]
    if (this.stage === ST.RUN) {
      if (wasHost || this.n() < 2) { this.stage = ST.SETTLE; this.timeout = wasHost ? TO.HOST : TO.SHORT; this.left = 0; this.restart = 0; this.back = 0 }
    } else if (this.stage === ST.PLAY && this.n() < 2) this.dissolve()
  }
  dissolve() {
    this.lastTeam = this.part
    this.matchId = 0; this.round = 0; this.stage = ST.NONE; this.mode = 0; this.host = 0; this.left = 0; this.timeout = TO.NONE
    this.part = 0; this.spec = 0; this.ord = []
    this.ready = this.restart = this.back = this.nextRound = this.pendingJoin = 0; this.solo = 0
  }
  mergePending(includeNext) {
    const want = this.pendingJoin | (includeNext ? this.nextRound : 0)
    for (const p of bits(want)) if (!has(this.part | this.solo, p) && this.n() < 8) {
      this.part |= bit(p); this.ord.push(p); this.spec &= ~bit(p)
    }
    this.pendingJoin = 0; this.nextRound = 0
  }
  tick() {
    this.sent = []
    // 1) 离线回收 + leaveMask（同一路径；只移除本人并压缩 ord，不重排）
    const leave = (this._leaveBit || 0)
    this._leaveBit = 0
    let gone = 0
    for (const p of bits(this.part | this.spec | this.solo)) if (!this.online.has(p)) gone |= bit(p)
    for (const p of bits(gone | leave)) {
      this.solo &= ~bit(p); this.spec &= ~bit(p); this.nextRound &= ~bit(p); this.pendingJoin &= ~bit(p)
      if (has(this.part, p)) this.leaveP(p)
    }
    // 2) 邀请 TTL（过期静默清槽）
    for (const inv of [...this.invites.values()]) {
      inv.ttl--
      if (inv.ttl <= 0) this.invites.delete(inv.id)
    }
    // 3) PLAY 60s（全准备→RUN；left≤1→回厅 timeout=1）
    if (this.stage === ST.PLAY) {
      if (this.part !== 0 && this.n() >= 2 && (this.ready & this.part) === this.part) { this.stage = ST.RUN; this.left = 0 }
      else if (this.left <= 1) { this.dissolve(); this.timeout = TO.PLAY }
      else this.left--
    }
    if (this.stage === ST.VOTE) {
      let c = 0, p = 0
      for (const x of this.players()) { const v = (this.picks[x] || {}).vote; if (v === 0) c++; else if (v === 1) p++ }
      if (c + p > 0) this.mode = p > c ? 1 : 0
    }
    // 4) 三类出箱槽（66/64/65 互不覆盖；同类型同拍覆盖）
    const emit = []
    if (this.qR) emit.push(this.qR)
    if (this.qI) emit.push(this.qI)
    if (this.qE) emit.push(this.qE)
    this.qR = null; this.qI = null; this.qE = null
    this.sent = emit
    return { snap: this.snapshot(), out: emit }
  }
  snapshot() {
    return { matchId: this.matchId, round: this.round, stage: this.stage, mode: this.mode, host: this.host, left: this.left, timeout: this.timeout,
      players: this.players(), ready: this.ready, restart: this.restart, back: this.back, nextRound: this.nextRound, pendingJoin: this.pendingJoin,
      part: this.part, spec: this.spec, solo: this.solo, online: [...this.online].reduce((m, p) => m | bit(p), 0) }
  }
  // B 图：读快照/ord 推导 team1/role；路由与教学验收
  routeB(from, kind, a, b, c, d, e, f, g, seq) {
    const snap = this.snapshot()
    const onlineMask = snap.online
    const ord = snap.players
    const n = ord.length
    const mode = snap.mode
    const n1 = mode === 1 ? (n < 2 ? n : Math.floor(n / 2)) : n
    const team1Mask = ord.slice(0, n1).reduce((m, p) => m | bit(p), 0)
    const partMask = ord.reduce((m, p) => m | bit(p), 0)
    const isPart = has(partMask, from)
    const isSpec = has(snap.spec, from)
    const wbit = bit(from)
    let to = 0, outKind = 0, oa = 0, ob = 0, oc = 0, od = 0, oe = 0, of_ = 0, og = 0, send = false
    if (kind === 53) {
      if ((snap.stage === ST.PLAY || snap.stage === ST.RUN) && isPart && e === snap.round && snap.matchId > 0) {
        const team = has(team1Mask, from) ? team1Mask : (partMask & ~team1Mask)
        to = team & ~wbit; outKind = 69; oa = from; ob = a; oc = b; od = c; oe = d; send = to !== 0
      }
    } else if (kind === 54) {
      to = onlineMask & ~wbit; outKind = 70; oa = from; ob = a; oc = b; send = to !== 0
    } else if (kind === 40) {
      to = onlineMask & ~wbit; outKind = 68; oa = a; ob = b; oc = c; od = d; oe = e; of_ = f; og = g; send = to !== 0
    } else if (kind >= 30 && kind <= 36) {
      if (snap.stage === ST.RUN && snap.matchId > 0 && a === snap.matchId && b === snap.round) {
        if (kind === 30) {
          if (isPart && from !== snap.host) { to = bit(snap.host); outKind = kind; oa = a; ob = b; oc = c; od = d; oe = e; of_ = f; og = g; send = to !== 0 }
        } else if (kind === 31) {
          if ((isPart || isSpec) && from !== snap.host) { to = bit(snap.host); outKind = kind; oa = a; ob = b; oc = c; od = d; oe = e; of_ = f; og = g; send = to !== 0 }
        } else if ((kind === 32 || kind === 33 || kind === 36) && from === snap.host) {
          to = (partMask | snap.spec) & ~wbit; outKind = kind; oa = a; ob = b; oc = c; od = d; oe = e; of_ = f; og = g; send = to !== 0
        }
      }
    } else if (kind === 20) {
      if (from === snap.host && snap.matchId > 0 && a === snap.matchId && b === snap.round && (snap.stage === ST.RUN || snap.stage === ST.SETTLE)) {
        to = (partMask | snap.spec) & ~wbit; outKind = kind; oa = a; ob = b; oc = c; od = d; oe = e; of_ = f; og = g; send = to !== 0
      }
    } else if (kind === 38) {
      // 教学：单机(solo & a=1) 或 多人 SETTLE+timeout=0+c==round+按 ord 角色匹配
      const grant = (id) => { this.granted.push([from, id]); this.ach.set(from, (this.ach.get(from) || 0) | (id === 7 ? 1 : id === 8 ? 2 : 4)) }
      if (a === 1 && has(snap.solo, from)) grant(7)
      else if (snap.stage === ST.SETTLE && snap.timeout === 0 && snap.matchId > 0 && c === snap.round && isPart) {
        const d = derive(ord, mode).by[from]
        if (d && d.role === a) grant(a === 1 ? 7 : a === 2 ? 8 : 9)
      }
    }
    if (send) this.route.push({ to: bits(to), from, kind: outKind, a: oa, b: ob, c: oc, d: od, e: oe, f: of_, g: og })
  }
}

// ================== 断言 ==================
let pass = 0, fail = 0
const ok = (c, name, extra) => { if (c) { pass++; console.log('PASS  ' + name) } else { fail++; console.log('FAIL  ' + name + (extra !== undefined ? ' :: ' + JSON.stringify(extra) : '')) } }
const fresh = (pids) => { const r = new Room(); for (const p of pids) r.online.add(p); return r }
{
  const r=fresh([1,2,3,4])
  r.part=bit(1)|bit(2); r.ord=[1,2]; r.solo=bit(3); r.spec=bit(4)
  r.pendingJoin=bit(3); r.nextRound=bit(4)
  r.mergePending(true)
  ok(!has(r.part,3) && has(r.solo,3),'预约不得抢占尚未结束的单机')
  ok(has(r.part,4) && !has(r.spec,4),'候补转参赛时撤销观战身份')
}

// A1 单场 + 第二场拒绝且当前局不变 + 出箱 66/64 同拍不互相覆盖
{
  const r = fresh([1, 5, 7, 9])
  r.recv(1, K.OPEN, 0)
  r.recv(1, K.PICK, r.matchId, 0, 0, 0, 1)
  r.recv(5, K.JOIN, 0, 0); r.recv(7, K.JOIN, 0, 0)
  const before = JSON.stringify(r.snapshot())
  r.recv(9, K.OPEN, 1)                  // 第二场 → 66 REJECT
  r.recv(1, K.INVITE, 0, 0, 0, 0, 4)    // 同拍邀请 → 64
  const t = r.tick()
  const k66 = t.out.find((p) => p.kind === 66), k64 = t.out.find((p) => p.kind === 64)
  ok(k66 && k66.a === 42 && k66.b === 1 && k66.to[0] === 9, 'A1 第二场 OPEN → 66 REJECT(42,1) 定向发起者', t.out)
  ok(k64 && k64.a === 4 && k64.to.sort().join(',') === '5,7,9', 'A1 同拍 64 邀请也发出（66/64 独立出箱槽不互相覆盖；scope0=在线非发起者含 P9）', k64)
  ok(r.matchId === 1 && r.stage === ST.VOTE && r.players().join(',') === '1,5,7', 'A1 拒绝第二场不改当前局（matchId/阶段/players 不变）')
  ok(before !== '' && r.n() === 3, 'A1 当前局 3 人')
}
// A2 组队投票+职责选择实际生效（2v2：teamPref 换边、rolePref 换位）
{
  const r = fresh([1, 2, 3, 4])
  r.recv(1, K.OPEN, 1) // pvp
  for (const p of [2, 3, 4]) r.recv(p, K.JOIN, 0, 0)
  // 全员投对抗；P1 选队2，P4 选队1，P2 选队1，P3 auto
  r.recv(1, K.PICK, r.matchId, 1, 2, 2, 1) // P1: pvp, team2, rotate
  r.recv(2, K.PICK, r.matchId, 1, 1, 1, 1) // P2: pvp, team1, action
  r.recv(3, K.PICK, r.matchId, 1, 0, 0, 1) // P3: auto
  r.recv(4, K.PICK, r.matchId, 1, 1, 0, 1) // P4: team1
  r.tick()
  ok(r.mode === 1, 'A2 全投对抗 → tick 后 mode=1')
  r.recv(1, K.START, r.matchId)
  // team1: pref1=[P2,P4] (c1=2 满); P1 pref2→team2; P3 auto→team2. team1={2,4}, team2={1,3}
  ok(r.players().join(',') === '2,4,3,1', 'A2 teamPref/rolePref 生效：ord=[2,4,3,1]（队1={2,4} 队2={3,1}）', r.players())
  const d = r.derive().by
  ok(d[2].team === 1 && d[4].team === 1 && d[1].team === 2 && d[3].team === 2, 'A2 分队按 teamPref（P1 选队2 → 队2；P2/P4 队1）', d)
  ok(d[2].role === 2 && d[4].role === 4 && d[3].role === 2 && d[1].role === 4, 'A2 队内前行动后旋转 + rolePref 生效（P1 选旋转→队2 旋转位；P3 auto→行动位）', d)
}
// A3 职责选择换位（合作 2 人：P5 选旋转、P7 选行动 → ord=[7,5]）
{
  const r = fresh([5, 7]); r.recv(5, K.OPEN, 0); r.recv(7, K.JOIN, 0, 0)
  r.recv(5, K.PICK, r.matchId, 0, 0, 2, 1) // P5 rolePref=2 rotate
  r.recv(7, K.PICK, r.matchId, 0, 0, 1, 1) // P7 rolePref=1 action
  r.tick(); r.recv(5, K.START, r.matchId)
  ok(r.players().join(',') === '7,5', 'A3 rolePref 生效：ord=[7,5]（P7 行动位、P5 旋转位）', r.players())
  const d = r.derive().by
  ok(d[7].role === 2 && d[5].role === 4, 'A3 角色按 ord：P7=行动(2)、P5=旋转(4)', d)
}
// A4 混合：2v2 换边+换位 → ord=[4,2,7,5]，B 图 MARK 按 ord 同队过滤
{
  const r = fresh([2, 4, 5, 7]); r.recv(5, K.OPEN, 1) // host=P5（不在队1）
  for (const p of [2, 4, 7]) r.recv(p, K.JOIN, 0, 0)
  r.recv(4, K.PICK, r.matchId, 1, 1, 1, 1) // P4: team1, action
  r.recv(2, K.PICK, r.matchId, 1, 1, 2, 1) // P2: team1, rotate
  r.recv(7, K.PICK, r.matchId, 1, 2, 1, 1) // P7: team2, action
  r.recv(5, K.PICK, r.matchId, 1, 2, 2, 1) // P5: team2, rotate
  r.tick(); r.recv(5, K.START, r.matchId)
  ok(r.players().join(',') === '4,2,7,5', 'A4 混合偏好 ord=[4,2,7,5]', r.players())
  const d = r.derive().by
  ok(d[4].role === 2 && d[2].role === 4 && d[7].role === 2 && d[5].role === 4, 'A4 角色按 ord', d)
  ok(r.derive().team1.has(4) && r.derive().team1.has(2) && !r.derive().team1.has(7) && !r.derive().team1.has(5), 'A4 队1={4,2} 队2={7,5}')
  for (const p of [2, 4, 5, 7]) r.recv(p, K.READY, r.matchId, 1, r.round)
  ok(r.stage === ST.RUN, 'A4 全 ready → RUN')
  r.route = []
  r.recv(4, K.MARK, 0, 1, 2, 1, r.round)
  ok(r.route.length === 1 && r.route[0].kind === 69 && r.route[0].to.join(',') === '2' && r.route[0].from === 4, 'A4 MARK P4 → 仅同队 P2（按 ord 队1 {4,2}，非玩家号）', r.route)
  r.route = []
  r.recv(7, K.MARK, 1, 3, 4, 2, r.round)
  ok(r.route.length === 1 && r.route[0].to.join(',') === '5', 'A4 MARK P7 → 仅同队 P5（队2 {7,5}）', r.route)
  r.route = []
  r.recv(2, K.MARK, 0, 1, 2, 1, r.round)
  ok(r.route.length === 1 && r.route[0].to.join(',') === '4', 'A4 MARK P2 → 仅同队 P4', r.route)
  r.route = []
  r.recv(4, K.MARK, 0, 1, 2, 1, r.round + 1)
  ok(r.route.length === 0, 'A4 MARK 旧轮（e!=round）丢弃')
  r.route = []
  r.recv(4, K.INPUT, r.matchId, r.round, 1, 0, 0, 0, 0, 1)
  ok(r.route.length === 1 && r.route[0].to.join(',') === '5', 'A4 INPUT P4 → 仅 host P5')
  r.route = []
  r.recv(7, K.INPUT, r.matchId, r.round, 1, 0, 0, 0, 0, 2)
  ok(r.route.length === 1 && r.route[0].to.join(',') === '5', 'A4 INPUT P7 → 仅 host P5')
  r.route = []
  r.recv(5, K.STATE, r.matchId, r.round, 7, 0, 0, 0, 0, 3)
  ok(r.route.length === 1 && r.route[0].to.sort().join(',') === '2,4,7', 'A4 host STATE → 参赛者（排除 host）')
  // 教学：按 ord 角色验收（P4 action → 8；P2 rotate → 9；P7 action → 8；P5 rotate → 9）；角色不符忽略
  r.recv(5, K.END, r.matchId, r.round, 1, 1, 0, 0, 0); r.tick()
  ok(r.stage === ST.SETTLE, 'A4 END → SETTLE')
  r.granted = []
  r.recv(4, K.GUIDE, 2, 8, r.round)   // P4 action
  r.recv(2, K.GUIDE, 4, 9, r.round)   // P2 rotate
  r.recv(7, K.GUIDE, 2, 8, r.round)   // P7 action
  r.recv(5, K.GUIDE, 4, 9, r.round)   // P5 rotate
  ok(r.granted.some(([p, id]) => p === 4 && id === 8) && r.granted.some(([p, id]) => p === 2 && id === 9), 'A4 教学按 ord：P4 行动→8、P2 旋转→9', r.granted)
  r.granted = []
  r.recv(4, K.GUIDE, 4, 9, r.round)   // P4 实为行动手，报旋转 → 忽略
  ok(r.granted.length === 0, 'A4 角色不符的 38 忽略')
  r.granted = []
  r.recv(4, K.GUIDE, 2, 8, r.round)   // 重复应收敛（模型仍记录；真实图 query 跳过已完成）
  ok(r.granted.some(([p, id]) => p === 4 && id === 8), 'A4 再次 38 可重报（真实图按已完成跳过）')
}
// A5 掉线不变位：只移除本人并压缩 ord，其余相对座次不变；不重排/不重选
{
  const r = fresh([1, 2, 3, 4]); r.recv(1, K.OPEN, 1)
  for (const p of [2, 3, 4]) r.recv(p, K.JOIN, 0, 0)
  r.recv(4, K.PICK, r.matchId, 1, 1, 1, 1); r.recv(2, K.PICK, r.matchId, 1, 1, 2, 1)
  r.recv(3, K.PICK, r.matchId, 1, 2, 1, 1); r.recv(1, K.PICK, r.matchId, 1, 2, 2, 1)
  r.tick(); r.recv(1, K.START, r.matchId)
  ok(r.players().join(',') === '4,2,3,1', 'A5 初始 ord=[4,2,3,1]', r.players())
  r.online.delete(2); r.tick()
  ok(r.players().join(',') === '4,3,1', 'A5 P2 掉线：ord 压缩为 [4,3,1]，其余相对座次不变（不重排/不重选）', r.players())
  ok(r.ord.indexOf(4) === 0 && r.ord.indexOf(3) === 1 && r.ord.indexOf(1) === 2, 'A5 剩余三人的相对顺序保持')
}
// A6 全房邀请逐人应答（首人不清槽、部分拒绝、最后一人才清）+ 过期 + 取消 + 再邀
{
  const r = fresh([1, 2, 3, 4, 5, 6, 7]); r.recv(1, K.OPEN, 0)
  r.recv(1, K.INVITE, 0, 0, 0, 0, 9)
  let t = r.tick()
  const s64 = t.out.find((p) => p.kind === 64)
  ok(s64 && s64.to.join(',') === '2,3,4,5,6,7' && s64.a === 9, 'A6 全房邀请一条 64 记录发 7 目标')
  ok(r.invites.get(9) && bits(r.invites.get(9).tgt).join(',') === '2,3,4,5,6,7', 'A6 待回应 6 人')
  r.recv(2, K.INV_RESP, 9, 1, r.matchId); t = r.tick()
  let p65 = t.out.find((p) => p.kind === 65)
  ok(r.invites.has(9) && bits(r.invites.get(9).tgt).join(',') === '3,4,5,6,7', 'A6 首人接受后记录保留、其余 5 人待回应')
  ok(p65 && p65.to.sort().join(',') === '1,2' && p65.b === 2 && p65.c === 2 && p65.g === 0, 'A6 65 定向 发起者|应答者（g=0）', p65)
  r.recv(3, K.INV_RESP, 9, 0, r.matchId); t = r.tick()
  p65 = t.out.find((p) => p.kind === 65)
  ok(r.invites.has(9) && bits(r.invites.get(9).tgt).join(',') === '4,5,6,7', 'A6 部分拒绝：其余 4 人邀请仍在')
  ok(p65 && p65.to.sort().join(',') === '1,3' && p65.b === 1 && p65.g === 0, 'A6 拒绝 65 定向 发起者|应答者（b=1）')
  for (const [p, b] of [[4, 1], [5, 1], [6, 1]]) r.recv(p, K.INV_RESP, 9, b, r.matchId)
  ok(r.invites.has(9) && bits(r.invites.get(9).tgt).join(',') === '7', 'A6 连续接受后仅剩 P7')
  r.recv(7, K.INV_RESP, 9, 1, r.matchId); t = r.tick()
  p65 = t.out.find((p) => p.kind === 65)
  ok(!r.invites.has(9), 'A6 最后一人应答后清槽')
  ok(p65 && p65.to.sort().join(',') === '1,7' && p65.g === 1, 'A6 65.g=1（待回应清零）', p65)
  ok(r.players().join(',') === '1,2,4,5,6,7', 'A6 接受者入 players（VOTE 追加），拒绝者不入', r.players())
  // 过期 + 再邀
  const r2 = fresh([1, 2]); r2.recv(1, K.OPEN, 0); r2.recv(1, K.INVITE, 0, 0, 0, 0, 3)
  for (let i = 0; i < 20; i++) r2.tick()
  ok(!r2.invites.has(3), 'A6 20s 过期清槽')
  r2.recv(2, K.INV_RESP, 3, 1, r2.matchId); let t2 = r2.tick()
  ok(t2.out.some((p) => p.kind === 66 && p.a === 46 && p.b === 7), 'A6 过期后应答 → 66 REJECT(46,7)')
  r2.recv(1, K.INVITE, 0, 0, 0, 0, 3); t2 = r2.tick()
  ok(r2.invites.has(3) && t2.out.some((p) => p.kind === 64 && p.a === 3), 'A6 再次邀约复用 id=3 成功')
  // 取消
  const r3 = fresh([1, 2, 3, 4]); r3.recv(1, K.OPEN, 0); r3.recv(1, K.INVITE, 0, 0, 0, 0, 5)
  r3.recv(2, K.INV_RESP, 5, 1, r3.matchId); r3.tick()
  r3.recv(1, K.INV_RESP, 5, 3, r3.matchId); let t3 = r3.tick()
  ok(!r3.invites.has(5), 'A6 发起方取消清槽')
  const c65 = t3.out.find((p) => p.kind === 65)
  ok(c65 && c65.to.sort().join(',') === '3,4' && c65.b === 3 && c65.c === 1 && c65.g === 1, 'A6 取消 65 定向剩余待回应者（b=3）', c65)
  r3.recv(3, K.INV_RESP, 5, 1, r3.matchId); t3 = r3.tick()
  ok(t3.out.some((p) => p.kind === 66 && p.b === 7), 'A6 取消后旧应答 → REJECT(46,7)')
}
// A7 60s 准备闸 / RUN 中 host 离开 / 重开全员 / RUN 回厅过半
{
  const r = fresh([1, 2, 3]); r.recv(1, K.OPEN, 0); r.recv(2, K.JOIN, 0, 0); r.recv(3, K.JOIN, 0, 0)
  r.recv(1, K.START, r.matchId); r.recv(1, K.READY, r.matchId, 1, r.round)
  for (let i = 0; i < 60; i++) r.tick()
  ok(r.matchId === 0 && r.stage === ST.NONE && r.timeout === TO.PLAY, 'A7 PLAY 60s 未全准备 → 回厅（timeout=1）')
  // RUN host leave
  const r2 = fresh([1, 2, 3]); r2.recv(1, K.OPEN, 0); r2.recv(2, K.JOIN, 0, 0); r2.recv(3, K.JOIN, 0, 0)
  r2.recv(1, K.START, r2.matchId); for (const p of [1, 2, 3]) r2.recv(p, K.READY, r2.matchId, 1, r2.round)
  r2.recv(3, K.LEAVE, r2.matchId); r2.tick()
  ok(r2.stage === ST.RUN && r2.players().join(',') === '1,2', 'A7 非 host 离开：RUN 继续')
  r2.online.delete(1); r2.tick()
  ok(r2.stage === ST.SETTLE && r2.timeout === TO.HOST && r2.host === 2, 'A7 host 掉线：RUN→SETTLE timeout=2，host 交最低剩余 P2')
  // restart 全员 + pending/next + RUN 回厅过半
  const r3 = fresh([1, 2, 3, 4]); r3.recv(1, K.OPEN, 0); for (const p of [2, 3, 4]) r3.recv(p, K.JOIN, 0, 0)
  r3.recv(1, K.START, r3.matchId); for (const p of [1, 2, 3, 4]) r3.recv(p, K.READY, r3.matchId, 1, r3.round)
  r3.online.add(5); r3.recv(5, K.JOIN, 0, 1); r3.recv(5, K.NEXT, 1, r3.matchId, r3.round)
  r3.recv(1, K.END, r3.matchId, r3.round, 1, 1, 0, 0, 0); r3.tick()
  ok(r3.stage === ST.SETTLE && r3.timeout === 0, 'A7 host END → SETTLE')
  for (const p of [1, 2, 3, 4]) r3.recv(p, K.RESTART, r3.matchId, 1, r3.round)
  r3.tick()
  ok(r3.stage === ST.PLAY && r3.round === 2 && r3.left === 59, 'A7 全员 RESTART → round=2 PLAY（tick 后 left=59）')
  ok(r3.players().join(',') === '1,2,3,4,5', 'A7 重开并入 nextRound 的 P5（追加尾部）', r3.players())
  for (const p of [1, 2, 3, 4, 5]) r3.recv(p, K.READY, r3.matchId, 1, r3.round)
  ok(r3.stage === ST.RUN, 'A7 第二轮全 ready → RUN')
  r3.recv(1, K.BACK, r3.matchId, 1, r3.round); r3.recv(2, K.BACK, r3.matchId, 1, r3.round); r3.tick()
  ok(r3.matchId !== 0 && r3.stage === ST.RUN, 'A7 RUN 中 2/5 同意未过半，保持对局')
  r3.recv(3, K.BACK, r3.matchId, 1, r3.round); r3.tick()
  ok(r3.matchId === 0 && r3.lastTeam === 0b11111, 'A7 RUN 中 3/5 过半 → 回厅解散，lastTeamMask=原 players')
}
// A8 教学时机：RUN 中忽略；异常中止不记；单机 a=1；1v1 全控
{
  const r = fresh([1, 2]); r.recv(1, K.OPEN, 0); r.recv(2, K.JOIN, 0, 0); r.recv(1, K.START, r.matchId)
  for (const p of [1, 2]) r.recv(p, K.READY, r.matchId, 1, r.round)
  const d = r.derive().by
  ok(d[1].role === 2 && d[2].role === 4, 'A8 合作 2 人：P1 行动/P2 旋转')
  r.recv(1, K.GUIDE, 2, 8, r.round); r.tick()
  ok(r.granted.length === 0, 'A8 RUN 中 38 忽略')
  r.online.delete(1); r.tick()  // host 离开 → SETTLE timeout=2（异常中止）
  ok(r.stage === ST.SETTLE && r.timeout === TO.HOST, 'A8 host 离开 → SETTLE timeout=2')
  r.granted = []
  r.recv(2, K.GUIDE, 4, 9, r.round)
  ok(r.granted.length === 0, 'A8 异常中止（timeout!=0）不记成就')
  const s = fresh([7]); s.recv(7, K.ACT, 1); s.recv(7, K.GUIDE, 1, 7, 0)
  ok(s.granted.some(([p, id]) => p === 7 && id === 7), 'A8 单机 solo + a=1 → 成就 7')
  s.granted = []; s.recv(7, K.GUIDE, 2, 8, 0)
  ok(s.granted.length === 0, 'A8 单机只接受 a=1')
  const pv = fresh([3, 6]); pv.recv(3, K.OPEN, 1); pv.recv(6, K.JOIN, 0, 0); pv.recv(3, K.START, pv.matchId)
  for (const p of [3, 6]) pv.recv(p, K.READY, pv.matchId, 1, pv.round)
  pv.recv(3, K.END, pv.matchId, pv.round, 1, 1, 0, 0, 0); pv.tick()
  pv.granted = []
  pv.recv(3, K.GUIDE, 1, 7, pv.round); pv.recv(6, K.GUIDE, 1, 7, pv.round)
  ok(pv.granted.some(([p, id]) => p === 3 && id === 7) && pv.granted.some(([p, id]) => p === 6 && id === 7), 'A8 1v1：双方全控 a=1 → 成就 7')
  // 合作 3 人奇数尾全控：P2 行动 / P4 旋转 / P6 全控
  const c3 = fresh([2, 4, 6]); c3.recv(2, K.OPEN, 0); c3.recv(4, K.JOIN, 0, 0); c3.recv(6, K.JOIN, 0, 0)
  c3.recv(2, K.START, c3.matchId)
  const d3 = c3.derive().by
  ok(d3[2].role === 2 && d3[4].role === 4 && d3[6].role === 1, 'A8 合作 3 人：队内前行动/后旋转/奇数尾全控', d3)
}
// A9 活动/单机/观战/B 路由
{
  const r = fresh([1, 2, 3, 4, 5]); r.recv(1, K.OPEN, 1)
  r.recv(2, K.JOIN, 0, 0); r.recv(3, K.JOIN, 0, 0)
  r.recv(4, K.ACT, 1); r.tick()
  ok(has(r.solo, 4) && !has(r.part, 4), 'A9 旁观成员单机：solo=1 且不在 players')
  r.recv(4, K.JOIN, 0, 0); r.tick()
  ok(has(r.part, 4) && !has(r.solo, 4), 'A9 单机玩家 JOIN → 离开单机入 players')
  r.recv(4, K.ACT, 1); r.tick()
  ok(has(r.part, 4) && !has(r.solo, 4), 'A9 已在局内 ACTIVITY=1 被忽略（保持参赛）')
  r.recv(5, K.JOIN, 0, 1); r.tick()
  ok(has(r.spec, 5), 'A9 P5 观战')
  r.recv(1, K.START, r.matchId)
  ok(r.players().join(',') === '1,2,3,4', 'A9 START → players [1,2,3,4]')
  for (const p of [1, 2, 3, 4]) r.recv(p, K.READY, r.matchId, 1, r.round)
  ok(r.stage === ST.RUN, 'A9 4 人全 ready → RUN')
  r.route = []
  r.recv(2, K.INPUT, r.matchId, r.round, 1, 0, 0, 0, 0, 1)
  ok(r.route.length === 1 && r.route[0].to.join(',') === '1', 'A9 INPUT P2 → 仅 host P1')
  r.route = []
  r.recv(1, K.INPUT, r.matchId, r.round, 1, 0, 0, 0, 0, 2)
  ok(r.route.length === 0, 'A9 host 自己的 INPUT 不转发')
  r.route = []
  r.recv(5, K.RESYNC, r.matchId, r.round, 0, 0, 0, 0, 0, 1)
  ok(r.route.length === 1 && r.route[0].to.join(',') === '1', 'A9 观战者 RESYNC → host')
  r.route = []
  r.recv(1, K.STATE, r.matchId, r.round, 7, 0, 0, 0, 0, 3)
  ok(r.route.length === 1 && r.route[0].to.sort().join(',') === '2,3,4,5', 'A9 host STATE → 参赛者+观战（排除 host）')
  r.route = []
  r.recv(2, K.STATE, r.matchId, r.round, 7, 0, 0, 0, 0, 4)
  ok(r.route.length === 0, 'A9 非 host 伪造 STATE 丢弃')
  r.route = []
  r.recv(5, K.EMOTE, 1, 4)
  ok(r.route.length === 1 && r.route[0].kind === 70 && r.route[0].to.sort().join(',') === '1,2,3,4', 'A9 EMOTE 观战→所有其他在线（70）')
  r.route = []
  r.recv(2, K.HELLO, 11, 22, 33, 44, 55, 66, 77)
  ok(r.route.length === 1 && r.route[0].kind === 68 && r.route[0].to.sort().join(',') === '1,3,4,5', 'A9 HELLO→68 NAME 其他在线者')
  r.route = []
  r.recv(1, K.END, r.matchId, r.round, 1, 1, 0, 0, 0)
  ok(r.route.length === 1 && r.route[0].kind === 20 && r.route[0].to.sort().join(',') === '2,3,4,5', 'A9 host 20 END → 参赛+观战')
  r.tick()
  ok(r.stage === ST.SETTLE, 'A9 END 后 SETTLE')
  r.route = []
  r.recv(2, K.INPUT, r.matchId, r.round, 1, 0, 0, 0, 0, 9)
  ok(r.route.length === 0, 'A9 SETTLE 后 INPUT 不再路由')
}
{
  const r=fresh([1,2,3])
  r.recv(1,K.OPEN,0)
  r.recv(2,K.JOIN,1,0)
  r.recv(3,K.ACT,1)
  r.invites.set(1,{id:1,from:1,tgt:bit(3),ttl:20})
  r.recv(3,K.INV_RESP,1,2)
  ok(!has(r.pendingJoin,3) && has(r.solo,3),'later invite preserves active solo without reserving START')
  r.recv(1,K.START)
  ok(r.stage===ST.PLAY && !has(r.part,3) && has(r.solo,3),'host start cannot interrupt reserved solo')
  ok((r.part & r.solo)===0,'part and solo masks remain disjoint while host starts')
  r.recv(3,K.ACT,0)
  r.recv(3,K.JOIN,r.matchId,0)
  ok(has(r.pendingJoin,3) && has(r.spec,3),'solo end explicitly reserves next entry')
  r.mergePending(true)
  ok(has(r.part,3) && !has(r.spec,3),'next round admits solo finisher exactly once')
  ok((r.part & r.solo)===0,'part and solo masks remain disjoint after next-round merge')
}
console.log('\n' + (fail === 0 ? 'ALL PASS' : 'FAILED') + ': ' + pass + ' passed, ' + fail + ' failed')
if (fail) process.exit(1)
