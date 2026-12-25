// Check the Git index (including staged files) even on a case-sensitive host.
import { execFileSync } from 'node:child_process'
import { pathToFileURL } from 'node:url'

export function checkPaths(paths) {
  const nodes = new Map()
  const problems = new Set()
  for (const name of paths) {
    const parts = name.split('/')
    let prefix = ''
    for (const [i, part] of parts.entries()) {
      prefix += (prefix ? '/' : '') + part
      if (/[<>:"\\|?*\u0000-\u001f]|[. ]$/.test(part) ||
          /^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³]) *(?:\.|$)/i.test(part)) {
        problems.add('Invalid Windows path: ' + prefix)
      }
      const key = prefix.toLowerCase()
      const file = i === parts.length - 1
      const prev = nodes.get(key)
      if (prev && (prev.prefix !== prefix || prev.file !== file)) {
        problems.add('Windows collision: ' + prev.prefix + ' / ' + prefix)
      } else nodes.set(key, { prefix, file })
    }
  }
  return [...problems]
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const names = execFileSync('git', ['ls-files', '--cached', '-z', '--full-name', ':/'],
    { encoding: 'utf8', maxBuffer: 128 * 1024 * 1024 }).split('\0').filter(Boolean)
  const problems = checkPaths(names)
  if (!names.length || problems.length) {
    console.error(problems.join('\n') || 'Empty Git index')
    process.exitCode = 1
  } else console.log('[paths] Windows-compatible index:', names.length)
}
