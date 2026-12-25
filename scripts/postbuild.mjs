import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)))
const repoRoot = path.resolve(root, '..')

export function copyBuildAssets(outDir) {
  const srcProto = path.join(
    repoRoot,
    'src',
    'thirdparty',
    'Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack',
    'protobuf',
    'gia.proto'
  )

  const distProto = path.resolve(repoRoot, outDir,
    'src',
    'thirdparty',
    'Genshin-Impact-Miliastra-Wonderland-Code-Node-Editor-Pack',
    'protobuf',
    'gia.proto'
  )

  fs.mkdirSync(path.dirname(distProto), { recursive: true })
  fs.copyFileSync(srcProto, distProto)
  console.log('[ok] copied', srcProto, '->', distProto)

  // Copy image-mode GIA template
  const srcImageTemplate = path.join(
    repoRoot,
    'src',
    'thirdparty',
    'miliastra-image-editor',
    'template',
    'image_template.gia'
  )
  const distImageTemplate = path.resolve(repoRoot, outDir,
    'src',
    'thirdparty',
    'miliastra-image-editor',
    'template',
    'image_template.gia'
  )
  fs.mkdirSync(path.dirname(distImageTemplate), { recursive: true })
  fs.copyFileSync(srcImageTemplate, distImageTemplate)
  console.log('[ok] copied', srcImageTemplate, '->', distImageTemplate)

  // Copy image editor web UI
  const srcWeb = path.join(repoRoot, 'src', 'image-editor', 'web', 'index.html')
  const distWeb = path.resolve(repoRoot, outDir, 'src', 'image-editor', 'web', 'index.html')
  fs.mkdirSync(path.dirname(distWeb), { recursive: true })
  fs.copyFileSync(srcWeb, distWeb)
  console.log('[ok] copied', srcWeb, '->', distWeb)

  const extraDtsFiles = [
    path.join(repoRoot, 'src', 'definitions', 'server_on_overloads.d.ts'),
    path.join(repoRoot, 'src', 'runtime', 'IR.d.ts')
  ]

  extraDtsFiles.forEach((srcFile) => {
    if (!fs.existsSync(srcFile)) return
    const rel = path.relative(path.join(repoRoot, 'src'), srcFile)
    const destFile = path.resolve(repoRoot, outDir, 'src', rel)
    fs.mkdirSync(path.dirname(destFile), { recursive: true })
    fs.copyFileSync(srcFile, destFile)
    console.log('[ok] copied', srcFile, '->', destFile)
  })

  const serverGlobalsSrc = path.join(repoRoot, 'src', 'runtime', 'server_globals.d.ts')
  const serverGlobalsDest = path.resolve(repoRoot, outDir,
    'src',
    'runtime',
    'server_globals.global.d.ts'
  )
  if (fs.existsSync(serverGlobalsSrc)) {
    fs.mkdirSync(path.dirname(serverGlobalsDest), { recursive: true })
    fs.copyFileSync(serverGlobalsSrc, serverGlobalsDest)
    console.log('[ok] copied', serverGlobalsSrc, '->', serverGlobalsDest)
  }

  // CLI 侧 protobuf schema（2026-10-23 补）：src/cli/client_ui/proto.ts 用
  // `path.dirname(import.meta.url)` 定位 `gia_proto.proto`，dist 里没有这份资产时
  // 任何 import 到 client_ui/proto 的 CLI 命令都会 ENOENT 崩掉（assets:creations 实测）。
  const srcCliProto = path.join(repoRoot, 'src', 'cli', 'client_ui', 'gia_proto.proto')
  const distCliProto = path.resolve(repoRoot, outDir, 'src', 'cli', 'client_ui', 'gia_proto.proto')
  if (fs.existsSync(srcCliProto)) {
    fs.mkdirSync(path.dirname(distCliProto), { recursive: true })
    fs.copyFileSync(srcCliProto, distCliProto)
    console.log(`[ok] copied ${srcCliProto} -> ${distCliProto}`)
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) copyBuildAssets('dist')
