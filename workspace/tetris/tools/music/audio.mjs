// Read-only BeydMusic AKPK streams. The browser gets only the requested PCM range.
// Format references: vgmstream (Wwise PTADPCM), fengzhou0w0/miliastra-beydmusic-player.
import { execFileSync } from 'node:child_process'
import { closeSync, openSync, readSync, fstatSync, readdirSync, existsSync } from 'node:fs'
import { join } from 'node:path'
import { Readable } from 'node:stream'
import { pipeline } from 'node:stream/promises'

function installation() {
  if (process.platform === 'win32') {
    try {
      const path = 'HKCU\\Software\\miHoYo\\HYP\\1_1\\hk4e_cn'
      return execFileSync('reg.exe', ['query', path, '/v', 'GameInstallPath'], {
        encoding:'utf8', windowsHide:true, stdio:['ignore','pipe','ignore']
      }).match(/REG_SZ\s+([^\r\n]+)/)?.[1].trim()
    } catch { /* explicit --game is also accepted */ }
  }
}

function read(fd, pos, n) {
  const b = Buffer.allocUnsafe(n)
  if (readSync(fd, b, 0, n, pos) !== n) throw Error('音乐包读取不完整')
  return b
}

function parseWem(file, fd, pos, size) {
  const b = read(fd, pos, Math.min(size, 4096))
  const tag = i => b.toString('ascii', i, i + 4)
  if (tag(0) !== 'RIFF' || tag(8) !== 'WAVE') return
  let channels, rate, align
  for (let i = 12; i + 8 <= b.length;) {
    const length = b.readUInt32LE(i + 4), at = i + 8
    if (at + length > size) return
    if (tag(i) === 'fmt ' && length >= 16 && at + 16 <= b.length) {
      if (b.readUInt16LE(at) !== 0x8311 || b.readUInt16LE(at + 14) !== 4) return
      channels = b.readUInt16LE(at + 2)
      rate = b.readUInt32LE(at + 4)
      align = b.readUInt16LE(at + 12)
    }
    if (tag(i) === 'data' && [1,2].includes(channels) && rate > 0 && rate <= 192000) {
      const stride = align / channels
      if (!Number.isInteger(stride) || stride <= 5 || stride > 512 || length < align) return
      const samples = 2 * stride - 8
      const frames = Math.floor(length / align)
      const frameBytes = samples * channels * 2
      if (frames * frameBytes > 0xffffffff - 44) return
      return {file, offset:pos + at, align, channels, rate, stride, samples, frameBytes,
        duration:frames * samples / rate, size:44 + frames * frameBytes}
    }
    i = at + length + (length & 1)
  }
}

export function scan(game = process.env.GENSHIN_GAME_DIR || installation()) {
  const streams = new Map(), issues = []
  const tail = 'StreamingAssets/AudioAssets/BeyondUGC'
  const dir = game && [join(game, 'YuanShen_Data', tail), join(game, 'GenshinImpact_Data', tail),
    join(game, tail), game].find(d => existsSync(join(d, 'BeydMusic0.pck')))
  if (!dir) return {streams, issues:['找不到 BeydMusic0.pck，请用 --game 指定游戏目录或 BeyondUGC。'], packages:0}
  const names = readdirSync(dir).filter(n => /^BeydMusic\d+\.pck$/i.test(n))
  for (const name of names) {
    const file = join(dir, name)
    let fd
    try {
      fd = openSync(file, 'r')
      const bytes = fstatSync(fd).size, head = read(fd, 0, 28)
      const table = 28 + head.readUInt32LE(12) + head.readUInt32LE(16)
      const end = head.readUInt32LE(4) + 8
      if (head.toString('ascii',0,4) !== 'AKPK' || end > bytes || end > 8e6 || table + 4 > end)
        throw Error('AKPK 表头无效')
      const data = read(fd, table, end - table)
      const count = data.readUInt32LE(0)
      if (4 + count * 20 > data.length) throw Error('索引不完整')
      for (let n = 0; n < count; n++) {
        const u = i => data.readUInt32LE(4 + n * 20 + i)
        const wem = u(0), pos = u(4) * u(12), size = u(8)
        const track = pos >= end && pos + size <= bytes && parseWem(file, fd, pos, size)
        if (!track || streams.has(wem)) issues.push(name + ' 无法识别或重复 ' + wem)
        else streams.set(wem, track)
      }
    } catch (e) { issues.push(name + ' ' + (e.code || e.message)) }
    finally { if (fd !== undefined) closeSync(fd) }
  }
  return {streams, issues, packages:names.length}
}

// PTADPCM residual magnitude is symmetric about codes 7/8. Build the small
// codebook once, then use integer prediction per channel, restarting every block.
const residual = new Int16Array(13 * 16)
const next = new Uint8Array(13 * 16)
for (let scale = 0; scale < 12; scale++) {
  for (let code = 0; code < 16; code++) {
    const k = scale * 16 + code, m = code < 8 ? 7 - code : code - 8
    residual[k] = (code < 8 ? -1 : 1) * (([1,3,5,7,10,14,20,28][m] << scale) >> 1)
    next[k] = Math.min(11, Math.max(0, scale + [-1,0,0,0,1,1,2,2][m])) * 16
  }
}

export function decode(s, input) {
  const pcm = Buffer.allocUnsafe(input.length / s.align * s.frameBytes)
  const step = s.channels * 2
  for (let start = 0, dst = 0; start < input.length; start += s.align, dst += s.frameBytes) {
    for (let c = 0; c < s.channels; c++) {
      const p = start + c * s.stride
      let prev = input.readInt16LE(p), cur = input.readInt16LE(p + 2)
      let index = Math.min(input[p + 4], 12) * 16, out = dst + c * 2
      pcm.writeInt16LE(prev, out)
      pcm.writeInt16LE(cur, out + step)
      for (let i = p + 5; i < p + s.stride; i++) {
        for (let shift = 0; shift <= 4; shift += 4) {
          const k = index + ((input[i] >> shift) & 15)
          const sample = Math.min(32767, Math.max(-32768, 2 * cur - prev + residual[k]))
          index = next[k]
          prev = cur
          cur = sample
          out += step
          pcm.writeInt16LE(cur, out + step)
        }
      }
    }
  }
  return pcm
}

function header(s) {
  const b = Buffer.alloc(44)
  b.write('RIFF')
  b.writeUInt32LE(s.size - 8, 4)
  b.write('WAVEfmt ', 8)
  b.writeUInt32LE(16, 16)
  b.writeUInt16LE(1, 20)
  b.writeUInt16LE(s.channels, 22)
  b.writeUInt32LE(s.rate, 24)
  b.writeUInt32LE(s.rate * 2 * s.channels, 28)
  b.writeUInt16LE(2 * s.channels, 32)
  b.writeUInt16LE(16, 34)
  b.write('data', 36)
  b.writeUInt32LE(s.size - 44, 40)
  return b
}

// Byte ranges need not start on a sample boundary. Decode only intersecting frames.
function* wav(s, start, end) {
  if (start < 44) yield header(s).subarray(start, end)
  if (end <= 44) return
  const fd = openSync(s.file, 'r')
  try {
    const last = Math.ceil((end - 44) / s.frameBytes)
    for (let i = Math.floor(Math.max(0, start - 44) / s.frameBytes); i < last; i += 256) {
      const raw = read(fd, s.offset + i * s.align, Math.min(256, last - i) * s.align)
      const pos = 44 + i * s.frameBytes
      yield decode(s, raw).subarray(Math.max(0, start - pos), end - pos)
    }
  } finally { closeSync(fd) }
}

export async function serveAudio(req, res, s) {
  const range = req.headers.range
  const match = /^bytes=(\d*)-(\d*)$/.exec(range)
  let start = 0, end = s.size
  if (range) {
    if (match?.[1]) {
      start = Number(match[1])
      if (match[2]) end = Math.min(end, Number(match[2]) + 1)
    } else if (match?.[2]) start = Math.max(0, end - Number(match[2]))
    else start = end
    if (start >= end) return res.writeHead(416, {'Content-Range':'bytes */' + s.size}).end()
    res.setHeader('Content-Range', 'bytes ' + start + '-' + (end - 1) + '/' + s.size)
  }
  res.writeHead(range ? 206 : 200, {'Content-Type':'audio/wav', 'Accept-Ranges':'bytes', 'Content-Length':end - start})
  if (req.method === 'HEAD') return res.end()
  await pipeline(Readable.from(wav(s, start, end), {objectMode:false}), res)
}
