import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync, execFileSync } from 'node:child_process'
import { appendFileSync, cpSync, mkdtempSync, readFileSync, realpathSync, rmSync } from 'node:fs'
import { basename, dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { review } from '../_build/js/debug/build/moonusage.js'

const cwd = fileURLToPath(new URL('../', import.meta.url))
const invoke = (...args) => spawnSync(process.execPath, ['usage.mjs', ...args], {
  cwd, encoding: 'utf8', windowsHide: true, timeout: 180_000
})

test('real backend evidence, exports and source isolation', () => {
  const api = new URL('../demo/consumer/pkg.generated.mbti', import.meta.url)
  const before = readFileSync(api)
  const result = invoke('demo', '--json')
  assert.equal(result.status, 0, result.stderr)
  const data = JSON.parse(result.stdout)
  assert.match(data.source_sha256, /^[0-9a-f]{64}$/)
  assert.equal(data.rows.length, 9)
  assert.deepEqual(data.errors, [])
  const get = key => data.rows.find(r => r.key === 'demo/preview/' + key)
  const preview = get('render::preview')
  assert.equal(preview.status, 'js-only')
  assert.equal(preview.js[0].total, 1)
  assert.equal(preview.native[0].total, 0)
  assert.equal(get('render::save').status, 'native-only')
  assert.equal(get('render::shared').status, 'both')
  assert.equal(get('render::shared').js[0].tests, 1)
  assert.equal(get('render::verify').status, 'tests-only')
  assert.equal(get('render::public_version').keep_hint, true)
  assert.equal(get('render::spare').status, 'no-internal-use')
  assert.equal(get('consumer::open_preview').status, 'unknown')
  assert.deepEqual(get('consumer::open_preview').native, [])
  assert.deepEqual(readFileSync(api), before)
})

test('strict still produces a readable report when evidence is missing', () => {
  const result = invoke('demo', '--strict')
  assert.equal(result.status, 2, result.stderr)
  assert.match(result.stdout, /render::preview .* js-only/)
  assert.match(result.stdout, /absent from Native/)
  assert.match(result.stdout, /keep hint: exports.mbt/)
})

test('invalid module, nested modules or flags never print a misleading report', () => {
  for (const args of [['demo/render'], ['.'], ['demo', '--unsafe']]) {
    const result = invoke(...args)
    assert.equal(result.status, 1)
    assert.equal(result.stdout, '')
    assert.match(result.stderr, /MoonUsage:/)
  }
})

test('help does not run the analyzer', () => {
  const result = invoke('--help')
  assert.equal(result.status, 0)
  assert.match(result.stdout, /--strict/)
})

function isolatedDemo(t) {
  const base = realpathSync(join(cwd, '_build'))
  assert.equal(dirname(base), realpathSync(cwd))
  const copy = mkdtempSync(join(base, 'scope-test-'))
  t.after(() => {
    assert.equal(dirname(realpathSync(copy)), base)
    assert.match(basename(copy), /^scope-test-[a-zA-Z0-9]{6}$/)
    rmSync(copy, { recursive: true, maxRetries: 3 })
  })
  cpSync(join(cwd, 'demo'), copy, {
    recursive: true,
    filter: path => !['_build', '.mooncakes', 'pkg.generated.mbti'].includes(basename(path))
  })
  return copy
}

test('a Native caller changes preview from JS only to both, without changing JS counts', t => {
  const copy = isolatedDemo(t)
  const preview = () => {
    const run = invoke(copy, '--json')
    assert.equal(run.status, 0, run.stderr)
    const result = JSON.parse(run.stdout)
    const row = result.rows.find(x => x.key === 'demo/preview/render::preview')
    assert.ok(row)
    return [row.status, row.js[0].total, row.js[0].tests, row.native[0].total, row.native[0].tests]
  }
  assert.deepEqual(preview(), ['js-only', 1, 0, 0, 0])
  appendFileSync(join(copy, 'consumer', 'consumer.mbt'), [
    '', '///|', '#cfg(target="native")', 'pub fn preview_on_native() -> String {',
    '  @render.preview()', '}', ''
  ].join('\n'))
  assert.deepEqual(preview(), ['both', 1, 0, 1, 0])
})

test('a full JS report cannot be paired with a package-filtered Native report', t => {
  const copy = isolatedDemo(t)
  const run = (...args) => execFileSync('moon', ['ide', 'analyze', '--target', ...args], {
    cwd: copy, encoding: 'utf8', windowsHide: true, timeout: 90_000
  })
  const js = run('js')
  const partial = run('native', 'render')
  assert.match(js, /package "demo\/preview\/consumer"/)
  assert.doesNotMatch(partial, /package "demo\/preview\/consumer"/)
  const result = JSON.parse(review(js, partial))
  assert.deepEqual(result.rows, [])
  assert.match(result.errors[0], /native: missing package demo\/preview\/consumer/)
})
