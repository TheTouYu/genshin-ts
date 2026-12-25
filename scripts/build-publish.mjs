import fs from 'node:fs'
import path from 'node:path'

const retryable = new Set(['EBUSY', 'EPERM', 'EACCES', 'ENOTEMPTY'])
export function renameWithRetry(from, to, rename = fs.renameSync) {
  for (let attempt = 0; ; attempt++) {
    try { rename(from, to); return }
    catch (err) {
      if (!retryable.has(err.code) || attempt >= 9) throw err
      Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 150)
    }
  }
}

export function remove(target) {
  fs.rmSync(target, { recursive: true, force: true, maxRetries: 6, retryDelay: 100 })
}

// Never copy over the live tree. If the OS keeps it locked, fail without changing it.
// A failed promotion restores the previous tree. Missing cache forces a full next build.
export function publish({ dist, tmp, staged, committed }, move = renameWithRetry) {
  const previous = dist + '.previous'
  if (fs.existsSync(previous)) throw new Error('Inspect existing rollback directory: ' + previous)
  for (const file of [staged, path.join(tmp, 'src/cli/gsts.js'), path.join(tmp, 'src/cli/client_ui/gia_proto.proto')]) {
    if (!fs.statSync(file).isFile() || !fs.statSync(file).size) throw new Error('Invalid build: ' + file)
  }
  const hadDist = fs.existsSync(dist)
  if (hadDist) move(dist, previous)
  try {
    fs.rmSync(committed, { force: true })
    move(tmp, dist)
    try {
      move(staged, committed)
    } catch (err) {
      move(dist, tmp)
      throw err
    }
  } catch (err) {
    if (hadDist && !fs.existsSync(dist)) move(previous, dist)
    throw err
  }
  if (hadDist) remove(previous)
}

// TS18003 on Win32: an open handle can prevent enumeration of the project root.
// Only reconstruct that level from literal tsconfig prefixes. TypeScript still
// expands globs, reads JSONC, resolves relative options and enforces excludes.
export async function explicitFiles(root) {
  const { default: ts } = await import('typescript')
  const config = path.join(root, 'tsconfig.json')
  const { config: raw, error } = ts.readConfigFile(config, ts.sys.readFile)
  if (error) throw new Error(ts.flattenDiagnosticMessageText(error.messageText, '\n'))
  const entries = dir => {
    const files = [], directories = []
    if (path.resolve(dir) === path.resolve(root)) {
      const prefixes = new Set((raw.include ?? []).map(x => x.replaceAll('\\', '/').replace(/^\.\//, '').split('/')[0]))
      for (const part of prefixes) {
        if (!part || /[*?]/.test(part)) throw new Error('Cannot enumerate implicit tsconfig root: ' + part)
        const stat = fs.statSync(path.join(root, part))
        if (stat.isFile()) files.push(part)
        else if (stat.isDirectory()) directories.push(part)
      }
    } else {
      for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        if (entry.isFile()) files.push(entry.name)
        else if (entry.isDirectory()) directories.push(entry.name)
      }
    }
    return { files, directories }
  }
  const host = { ...ts.sys, readDirectory: (dir, ext, excludes, includes, depth) =>
    ts.matchFiles(dir, ext, excludes, includes, ts.sys.useCaseSensitiveFileNames, root, depth, entries, ts.sys.realpath) }
  const result = ts.parseJsonConfigFileContent(raw, host, root, undefined, config)
  if (result.errors.length || !result.fileNames.length) {
    throw new Error('Explicit file list unavailable: ' + result.errors.map(e => e.messageText).join(', '))
  }
  return result.fileNames
}
