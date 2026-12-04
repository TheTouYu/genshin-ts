// 候选注入：把编译好的 .gia 注入到**候选副本** .gil（源图只读，不覆盖）。
//
// 为什么不用 `node bin/gsts.mjs <gia> -c ...`：CLI 的注入路径是
// `maybeInjectGia()` → resolveGilTarget(mapId) → injectGilFile({gilPath})，**无 outPath 选项**，
// 一定原地写 BeyondLocal 里的真实地图。注入器本身支持 outPath
// （src/injector/types.ts InjectGilFileOptions.outPath），所以候选注入走这个薄封装。
//
// 用法（仓库根）：
//   node_modules/.bin/tsx tests/qax_server_signal/tools/inject-candidate.mts \
//     --gil .scratch/qax-server-signal/work/step1-graph.gil \
//     --gia .scratch/qax-server-signal/dist/graph.gia \
//     --target 1073741825 \
//     --out .scratch/qax-server-signal/work/step2-injected.gil
//
// 约束：--out 必须不存在（防覆盖）；--gil 与 --out 必须不同（源图只读）。
import { createHash } from 'node:crypto'
import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'

import { injectGilFile } from '../../../src/injector/index.js'

function usage(exitCode = 1): never {
  console.error(
    [
      'Usage: tsx tests/qax_server_signal/tools/inject-candidate.mts --gil <in.gil> --gia <graph.gia> --target <graphId> --out <out.gil>',
      '',
      '  --gil     源 GIL（候选副本；只读）',
      '  --gia     编译产物 .gia',
      '  --target  目标 NodeGraph ID（必须已在 --gil 里建好空图占位）',
      '  --out     输出候选 GIL（必须不存在，且不得等于 --gil）'
    ].join('\n')
  )
  process.exit(exitCode)
}

function parseArgv(argv: readonly string[]): Record<string, string> {
  const out: Record<string, string> = {}
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === '--help' || a === '-h') usage(0)
    if (!a.startsWith('--')) usage()
    const v = argv[++i]
    if (v === undefined) usage()
    out[a.slice(2)] = v
  }
  return out
}

const args = parseArgv(process.argv.slice(2))
const gilPath = args.gil ? path.resolve(args.gil) : undefined
const giaPath = args.gia ? path.resolve(args.gia) : undefined
const outPath = args.out ? path.resolve(args.out) : undefined
const targetId = args.target !== undefined ? Number(args.target) : undefined
if (!gilPath || !giaPath || !outPath || !targetId || !Number.isFinite(targetId)) usage()
if (gilPath === outPath) throw new Error('[error] --out must differ from --gil (source GIL is read-only)')
if (existsSync(outPath)) throw new Error(`[error] output already exists: ${outPath}`)

const sha = (p: string) => createHash('sha256').update(readFileSync(p)).digest('hex')
const sourceSha = sha(gilPath)
const giaSha = sha(giaPath)

const result = injectGilFile({ gilPath, giaPath, targetId, outPath })
const outBytes = new Uint8Array(readFileSync(outPath))

console.log(
  JSON.stringify(
    {
      source: { path: gilPath, sha256: sourceSha, size: readFileSync(gilPath).length },
      gia: { path: giaPath, sha256: giaSha, size: readFileSync(giaPath).length },
      targetId,
      mode: result.mode,
      out: { path: result.outPath, sha256: sha(outPath), size: outBytes.length }
    },
    null,
    2
  )
)
