import { dirname, join, resolve } from 'node:path'
import { homedir } from 'node:os'

// CLI takes LocalLow, while legacy client deployment takes the game directory.
export function resolveDeployPaths(env = process.env) {
  const fallback = process.platform === 'win32'
    ? join(dirname(env.LOCALAPPDATA || join(homedir(), 'AppData/Local')), 'LocalLow')
    : join(env.HOME || homedir(), '.local/share/anime-game-launcher/prefix/drive_c/users/h/AppData/LocalLow')
  const input = resolve(env.GSTS_LOCALLOW_DIR || fallback)
  const gameRoot = input.replace(/\\/g, '/').endsWith('/miHoYo/原神')
    ? input : join(input, 'miHoYo', '原神')
  return { gameRoot, localLowRoot: dirname(dirname(gameRoot)) }
}
