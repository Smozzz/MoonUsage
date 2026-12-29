import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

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
