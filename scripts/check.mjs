import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'
const root = fileURLToPath(new URL('../', import.meta.url))
for (const [cmd, ...args] of [
  ['moon', 'fmt', '--check'],
  ['moon', 'check', '--target', 'js', '--deny-warn'],
  ['moon', 'test', '--target', 'js', '--deny-warn'],
  ['moon', 'build', '--target', 'js', '--deny-warn'],
  [process.execPath, '--test', 'test/cli.test.mjs', 'test/manifest.test.mjs']
]) {
  const run = spawnSync(cmd, args, { cwd: root, windowsHide: true, stdio: 'inherit' })
  if (run.error) throw run.error
  if (run.status !== 0) process.exit(run.status ?? 1)
}
