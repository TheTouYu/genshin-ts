// @status: active (2026-12-25; resolve the real shared skill, preserve caller cwd)
import {realpathSync} from 'node:fs'
import {fileURLToPath,pathToFileURL} from 'node:url'
const script=pathToFileURL(realpathSync(fileURLToPath(import.meta.url)))
await import(new URL('../../../../frameworks/game-studio/studio.mjs',script))
