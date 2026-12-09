#!/usr/bin/env node
// 数值异常取证：从「已解码的 frames 目录」找 NaN 首次出现点并定位到产生它的节点。
// 用法：
//   node .agents/skills/debug-log-investigator/scripts/scan_nan_sessions.mjs <decoded-root>
// decoded-root 下应有 query-01/frames.txt（gia_log_query.py batch --out 的产物）。
// 规则来源：2026-12-09 足球冻结 bug（日志 3691）——asin 输入 1.1218 → NaN，
//   一拍之内灌进球位/球速并写进持久化技能变量。skill SKILL.md「数值异常取证」。
import { readFileSync, readdirSync } from 'node:fs';

const root = process.argv[2];
if (!root) { console.error('usage: scan_nan_sessions.mjs <decoded-root>'); process.exit(2); }

// 常见技能变量槽（足球地图 1073741827）；其他项目用 --slot 自行扩展
const SLOT = {
  1207959553: 'bx', 1207959554: 'by', 1207959555: 'bz',
  1207959556: 'vx', 1207959559: 'vy', 1207959560: 'vz',
  1207959557: 'tick', 1207959562: 'mode',
};
const FUNC_NODES = /反正弦|反余弦|平方根|除法|log|atan|asin|acos|sqrt/i;

const dec = (p) => { let v = 0, s = 0; for (const b of p) { v += (b & 0x7f) * 2 ** s; s += 7; if (!(b & 0x80)) break; } return v; };

const frameDirs = [];
for (const x of readdirSync(root)) {
  if (/^query-\d+$/.test(x)) frameDirs.push(root + '/' + x);
  else {
    let sub = [];
    try { sub = readdirSync(root + '/' + x); } catch { continue; }
    for (const y of sub) if (/^query-\d+$/.test(y)) frameDirs.push(root + '/' + x + '/' + y);
  }
}
const recs = [];
for (const fd of frameDirs.sort()) {
  let txt = '';
  try { txt = readFileSync(fd + '/frames.txt', 'utf8'); } catch { continue; }
  for (const block of txt.split(/^=== rec/m)) {
    if (!block.trim()) continue;
    const rec = Number((block.match(/^(\d+)/) || [])[1]);
    const lines = block.split('\n');
    const slot = {}; const nanSlots = [];
    for (const ln of lines) {
      const m = ln.match(/IN0:20=\[([^\]]*)\]/);
      if (!m) continue;
      const p = m[1].split(',').map((x) => Number(x.trim()));
      if (!(p.length === 8 && p[0] === 8 && p[1] === 1 && p[2] === 16)) continue;
      const nm = SLOT[dec(p.slice(3))];
      if (!nm) continue;
      // ⚠️ 必须按**原始文本**判 NaN：Number.isFinite(NaN) 会把 NaN 静默丢弃，
      //    于是"冻结的拍"看起来像"没记录"，这正是本轮误判的起点。
      if (/IN1:(Float|Integer)=nan/i.test(ln)) { slot[nm] = NaN; nanSlots.push(nm); continue; }
      const fm = ln.match(/IN1:(?:Float|Integer)=([-0-9.e+]+)/);
      if (fm) { const v = Number(fm[1]); if (Number.isFinite(v)) slot[nm] = v; }
    }
    recs.push({ rec, lines, ...slot, nan: nanSlots.join(',') });
  }
}
recs.sort((a, b) => a.rec - b.rec);

// ── 划局：tick 回退即新的一局（同文件多次试玩）──
const sessions = []; let cur = [];
for (const r of recs) {
  if (cur.length && Number.isFinite(r.tick) && Number.isFinite(cur[cur.length - 1].tick) && r.tick < cur[cur.length - 1].tick) { sessions.push(cur); cur = []; }
  cur.push(r);
}
if (cur.length) sessions.push(cur);

console.log('records=' + recs.length + ' sessions=' + sessions.length);
let firstBad = null;
sessions.forEach((s, i) => {
  const ticks = s.filter((r) => Number.isFinite(r.tick)).map((r) => r.tick);
  const bad = s.filter((r) => r.nan);
  console.log('  S' + (i + 1) + ' recs=' + s.length + ' tick=' + ticks[0] + '->' + ticks[ticks.length - 1] +
    ' nanRecs=' + bad.length +
    (bad.length ? ' firstNaNtick=' + bad[0].tick + ' slots=' + bad[0].nan : ''));
  if (bad.length && !firstBad) firstBad = bad[0];
});

if (!firstBad) { console.log('\n未发现 NaN 写入。'); process.exit(0); }

// ── 选「转变局」：开局就 NaN 的局说明日志是在故障后才开的，不能当源头 ──
let trans = null;
sessions.forEach((s, i) => {
  const badIdx = s.findIndex((r) => r.nan);
  if (badIdx > 0 && !trans) trans = { session: i + 1, rec: s[badIdx], prev: s[badIdx - 1] };
});
if (!trans) {
  console.log("\n所有含 NaN 的局都是「开局即坏」（用户在故障后才开日志）⇒ 本文件没有故障发生点，需换一份含转变点的日志。");
  process.exit(0);
}
const bad = trans.rec, prev = trans.prev;
console.log("\n转变点：S" + trans.session + " rec=" + bad.rec + " tick=" + bad.tick);
console.log("  上一拍 tick=" + prev.tick + " bx=" + prev.bx + " bz=" + prev.bz + " vx=" + prev.vx + " vz=" + prev.vz);
console.log("  本拍   tick=" + bad.tick + " slots=" + bad.nan);

// ── 找 NaN 产生者：优先「函数节点输出 NaN 且输入全有限」，可回溯 2 条记录 ──
//    NaN 常常是**上一拍**产生、这一拍才被读出来（写进持久化槽后跨拍传播），所以要回看。
// 注意：本工具链里 asin/sin/cos 不是独立节点名，而是「双分支/设置局部变量」+ EnumItem 编码
//（1704=反正弦 1700/1701=sin/cos，见 references/encoding.md），所以产生者靠
// 「OUT 变 NaN 且 IN 里有有限的 Float」来判，不能靠节点名。
const isFunc = (ln) => /=(?!)|EnumItem=17[0-9][0-9]/i.test(ln) || FUNC_NODES.test(ln);
// 传播型节点只是搬运 NaN，不能当产生者（否则永远停在「读槽」那一帧）
const PROP = /设置局部变量|获取局部变量|查询技能变量|获取技能变量|获取自定义变量|设置技能变量/;
const outNan = (ln) => /OUT\d*:(?:Float|Integer)=nan/i.test(ln);
const inNan = (ln) => {
  const i = ln.indexOf("| OUT");
  return /=(nan|NaN)/i.test(i > 0 ? ln.slice(0, i) : ln);
};
function findProducer(lines) {
  let best = -1;
  for (let i = 0; i < lines.length; i++) {
    const ln = lines[i];
    if (!outNan(ln) || inNan(ln) || PROP.test(ln)) continue;
    if (isFunc(ln)) return i;            // 函数节点直接产出 NaN = 最可信
    if (best < 0) best = i;              // 次选：任何「输入无 NaN、输出 NaN」的节点
  }
  return best;
}
const sess = sessions[trans.session - 1];
const idxBad = sess.indexOf(bad);
// 在 [idxBad-5, idxBad] 里挑**最早**那一处「函数域错误」：EnumItem=17xx 且 OUT 为 NaN、IN 有限
let where = null;
for (let k = Math.max(0, idxBad - 5); k <= idxBad; k++) {
  const r = sess[k];
  for (let i = 0; i < r.lines.length; i++) {
    const ln = r.lines[i];
    if (!/EnumItem=17\d\d/.test(ln)) continue;
    if (!/OUT\d*:(?:Float|Integer)=nan/i.test(ln)) continue;
    const ins = ln.slice(0, ln.indexOf("| OUT"));
    if (/=(nan|NaN)/i.test(ins)) continue;
    if (!/IN\d*:Float=[-0-9.e+]+/.test(ins)) continue;
    where = { rec: r, at: i, tick: r.tick, back: idxBad - k };
    break;
  }
  if (where) break;
}
if (!where) {
  const at = bad.lines.findIndex((l) => /=nan/i.test(l));
  where = { rec: bad, at, tick: bad.tick, back: 0 };
}console.log("\nNaN 产生者：rec=" + where.rec.rec + " tick=" + where.tick + (where.back ? "（比转变点早 " + where.back + " 拍）" : "") + " frame=" + where.at);
for (let i = Math.max(0, where.at - 8); i <= Math.min(where.rec.lines.length - 1, where.at + 3); i++) {
  const ln = where.rec.lines[i];
  const tag = isFunc(ln) ? "  <== 函数节点：查定义域" : "";
  console.log("  " + ln.slice(0, 175) + tag);
}
console.log("\n判据：asin/acos 输入 |x|>1、sqrt 负数、除数为 0 会直接产出 NaN；" +
  "若它被写进**持久化**容器（技能变量/自定义变量），跨拍与跨局都救不回来，必须同时修产生点与加自愈。");
