#!/usr/bin/env node
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync,
  readdirSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { basename, dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { review } from './_build/js/debug/build/moonusage.js'
import { checkManifest } from './manifest.mjs'

const usage = 'node usage.mjs <trusted-module> [--json] [--strict]'
const here = dirname(fileURLToPath(import.meta.url))
const targets = ['js', 'native']

function moon(cwd, args) {
  const p = spawnSync('moon', args, {
    cwd, encoding: 'utf8', timeout: 90_000, maxBuffer: 32 * 1024 * 1024,
    windowsHide: true, env: { ...process.env, NO_COLOR: '1' }
  })
  if (p.error) throw p.error
  if (p.status !== 0 || (args[0] !== 'check' && !p.stdout.trim())) {
    throw Error('moon ' + args.join(' ') + ' failed. ' + (p.stderr.trim() || p.stdout.trim()).slice(-1000))
  }
  if (p.stderr.trim()) process.stderr.write(p.stderr)
  return p.stdout
}

// Snapshot the inputs once. Give each backend a fresh copy so generated
// interface files and build caches cannot leak into the other analysis.
function capture(root) {
  if (!existsSync(join(root, 'moon.mod'))) throw Error('Expected a module root with moon.mod')
  const files = new Map()
  const hash = createHash('sha256')
  function walk(rel) {
    const dir = join(root, rel)
    for (const name of readdirSync(dir).sort()) {
      if (name.startsWith('.') || ['_build', 'node_modules'].includes(name)) continue
      const key = rel ? rel + '/' + name : name
      const path = join(root, key)
      const info = lstatSync(path)
      if (info.isSymbolicLink()) throw Error('Unsupported symbolic link: ' + key)
      if (info.isDirectory()) { walk(key); continue }
      if (/^moon\.work(\.json)?$/.test(name) ||
          (rel && /^moon\.mod(\.json)?$/.test(name))) {
        throw Error('One standalone module is required: ' + key)
      }
      const manifest = /^moon\.(mod|pkg)(\.json)?$/.test(name)
      if (!manifest && !/\.mbt(\.md)?$/.test(name)) continue
      if (!info.isFile()) throw Error('Expected regular file: ' + key)
      const data = readFileSync(path)
      if (manifest) checkManifest(key, data.toString())
      files.set(key, data)
      hash.update(JSON.stringify([key, data.length])).update(data)
    }
  }
  walk('')
  return { files, digest: hash.digest('hex') }
}

function run(source) {
  const { files, digest } = capture(realpathSync(source))
  const base = realpathSync(join(here, '_build'))
  if (dirname(base) !== realpathSync(here)) throw Error('Unexpected build directory')
  const tmp = mkdtempSync(join(base, 'moonusage-'))
  try {
    const version = moon(here, ['version']).trim().split(/\r?\n/)[0]
    const commands = []
    const reports = targets.map(target => {
      const dir = join(tmp, target)
      for (const [name, data] of files) {
        const file = join(dir, name)
        mkdirSync(dirname(file), { recursive: true })
        writeFileSync(file, data, { flag: 'wx' })
      }
      // ide analyze can exit successfully with an incomplete report after
      // compiler errors. Require a clean check of this exact copy first.
      const check = ['check', '--target', target, '--frozen', '--quiet']
      const analyze = ['ide', 'analyze', '--target', target]
      commands.push('moon ' + check.join(' '), 'moon ' + analyze.join(' '))
      moon(dir, check)
      return moon(dir, analyze)
    })
    const result = JSON.parse(review(...reports))
    if (result.errors.length) throw Error(result.errors.join('\n'))
    if (!result.rows.length) throw Error('No supported public functions found')
    return {
      schema: 1, version, source_sha256: digest, file_count: files.size,
      commands, ...result
    }
  } finally {
    // Only clean up the temporary child created by this invocation.
    if (dirname(tmp) === base && /^moonusage-[a-zA-Z0-9]{6}$/.test(basename(tmp)) &&
        realpathSync(tmp) === tmp) rmSync(tmp, { recursive: true, maxRetries: 3 })
  }
}

function markdown(result) {
  const lines = [
    '# MoonUsage', '',
    result.version + ' · ' + result.file_count + ' source files · ' + result.source_sha256.slice(0, 12),
    '', 'Counts show total / test references at report line L. Tests are part of the total.',
    'A missing record is unknown. Same-package calls and external users may be absent from these counts.',
    'A zero count does not establish that removal is safe.',
    '', '| Function | JS | Native | Non-test use | Review notes |',
    '| --- | --- | --- | --- | --- |'
  ]
  const counts = a => a.map(e => e.total + '/' + e.tests + ' L' + e.line).join(', ') || '—'
  for (const row of result.rows) {
    const notes = [row.keep_hint && 'keep hint: exports.mbt', row.reason].filter(Boolean)
    lines.push('| ' + [row.key, counts(row.js), counts(row.native), row.status, notes.join(' · ')].join(' | ') + ' |')
  }
  if (result.skipped.length) lines.push('', '## Outside scope', '', ...result.skipped.map(s => '- ' + s))
  return lines.join('\n')
}

try {
  const args = process.argv.slice(2)
  if (args.length === 1 && args[0] === '--help') {
    console.log(usage)
  } else {
    if (!args[0] || args[0].startsWith('-') ||
        args.slice(1).some(s => !['--json', '--strict'].includes(s))) throw Error(usage)
    const result = run(resolve(args[0]))
    console.log(args.includes('--json') ? JSON.stringify(result, null, 2) : markdown(result))
    if (args.includes('--strict') &&
        (result.skipped.length || result.rows.some(r => r.status === 'unknown'))) process.exitCode = 2
  }
} catch (error) {
  console.error('MoonUsage: ' + error.message)
  process.exitCode = 1
}
