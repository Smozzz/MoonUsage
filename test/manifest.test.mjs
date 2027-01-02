import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { basename, dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { checkManifest } from '../manifest.mjs'

const cwd = fileURLToPath(new URL('../', import.meta.url))

test('only nonempty module imports declare dependencies', () => {
  for (const source of [
    '\uFEFF// import {\r\nimport { // nothing\r\n}',
    'description = "import { \\"an/example\\" } // not a comment"',
    'import {} for "test"\nimport // other\n{ }'
  ]) checkManifest('moon.mod', source)
  for (const source of [
    'import { "vendor/lib@1.0.0" }',
    'import // comment with }\r\n { // next line\r\n "vendor/lib@1.0.0", }',
    'description = "https://example.org/"\nimport {} \nimport{"x/y@1.0.0"} for "test"'
  ]) assert.throws(() => checkManifest('moon.mod', source), /external imports/)
})

test('hook names in strings, nested maps, aliases and comments are ordinary data', () => {
  for (const source of [
    'import { "project/lib/pre_build" as @rule }',
    'options(targets: { "pre_build": ["js"], "pre-build.mbt": ["native"] })',
    'options("t\\u0061rgets": { "rule": ["js"] })',
    '// pre_build: "ignored"\r\n// dev_build(rule: "unused")\n',
    'import { "project/with/pre-build" } // rule('
  ]) checkManifest('app/moon.pkg', source)
  checkManifest('app/moon.pkg.json', '\uFEFF{"import":["example/pre-build"]}')
})

// Call the guard directly. Never pass a hook or dependency to the toolchain.
test('rejects actual hook declarations before invoking the compiler', () => {
  for (const [path, source] of [
    ['moon.mod', 'rule(name: "r", command: "unused")'],
    ['a/moon.pkg', 'rule // split\n(name: "r", command: "unused")'],
    ['a/moon.pkg', 'dev_build(rule: "r", input: "a", output: "b")'],
    ['a/moon.pkg', 'options(pre_build: [])'],
    ['a/moon.pkg', 'options("pre-build": [])'],
    ['a/moon.pkg', 'options( targets: {}, "pre\\u002dbuild" // key\n : [] )'],
    ['a/moon.pkg', 'options("pre\\u005fbuild": [])'],
    ['a/moon.pkg.json', '{"pre-build": []}'],
    ['a/moon.pkg.json', '{"pre\\u005fbuild": []}']
  ]) assert.throws(() => checkManifest(path, source), /Build hooks are unsupported/)
})

test('rejects malformed strings and mixed module formats', () => {
  assert.throws(() => checkManifest('moon.mod', 'description = "unterminated\nimport {'))
  assert.throws(() => checkManifest('moon.pkg', '/* pre-build */'))
  assert.throws(() => checkManifest('moon.mod.json', '{}'))
  assert.throws(() => checkManifest('moon.pkg.json', '{"broken":'))
})

// Two packages are intentional. An incomplete analysis can omit the caller
// entirely, leaving a plausible but incorrect zero next to value().
function fixture(t, {
  lib = 'lib', alias, mod = '', pkg = '', extra = '', caller = '', file = 'lib.mbt'
} = {}) {
  const base = realpathSync(join(cwd, '_build'))
  assert.equal(dirname(base), realpathSync(cwd))
  const root = mkdtempSync(join(base, 'manifest-test-'))
  t.after(() => {
    assert.equal(dirname(realpathSync(root)), base)
    assert.match(basename(root), /^manifest-test-[a-zA-Z0-9]{6}$/)
    rmSync(root, { recursive: true, maxRetries: 3 })
  })
  const put = (path, data) => {
    const dest = join(root, path)
    mkdirSync(dirname(dest), { recursive: true })
    writeFileSync(dest, data, { flag: 'wx' })
  }
  put('moon.mod', 'name = "sample/use"\nversion = "0.1.0"\n' + mod)
  put(lib + '/moon.pkg', pkg)
  put(lib + '/' + file, 'pub fn value() -> Int { 7 }\n' + extra)
  const suffix = alias ? ' @' + alias : ''
  put('client/moon.pkg', 'import { "sample/use/' + lib + '"' + suffix + ' }\n')
  put('client/use.mbt', 'pub fn read() -> Int { @' + (alias ?? lib) + '.value() }\n' + caller)
  return root
}

function run(root, ...args) {
  return spawnSync(process.execPath, ['usage.mjs', root, ...args], {
    cwd, encoding: 'utf8', windowsHide: true, timeout: 180_000
  })
}

for (const [label, options] of [
  ['internal package called pre_build', { lib: 'pre_build' }],
  ['package path containing a space', { lib: 'lib space', alias: 'lib' }],
  ['import in a module comment', { mod: '// Example: import {\r\n' }],
  ['pre-build in a package comment', { pkg: '// No pre-build step here.\n' }],
  ['URL, escaped quotes and an empty dependency block', {
    mod: 'description = "https://example.org/ \\"import {\\""\nimport // no deps\n{ // none\n}\n'
  }],
  ['a file named pre_build in a target map', {
    file: 'pre_build.mbt', pkg: 'options(targets: { "pre_build.mbt": ["js", "native"] })\n'
  }]
]) {
  test('accepts ' + label + ' and retains both callers', t => {
    const input = fixture(t, options)
    const result = run(input, '--json', '--strict')
    assert.equal(result.status, 0, result.stderr)
    const report = JSON.parse(result.stdout)
    const name = 'sample/use/' + (options.lib ?? 'lib') + '::value'
    const row = report.rows.find(r => r.key === name)
    assert.equal(row?.status, 'both')
    for (const side of [row.js, row.native]) {
      assert.equal(side.length, 1)
      assert.equal(side[0].total, 1)
      assert.equal(side[0].tests, 0)
    }
  })
}

for (const [label, options, target] of [
  ['syntax error after a valid public function', { extra: 'pub fn broken(\n' }, 'js'],
  ['Native-only type error', {
    caller: '#cfg(target="native")\npub fn invalid() -> Int { true }\n'
  }, 'native']
]) {
  test('no partial report on ' + label, t => {
    const result = run(fixture(t, options), '--json', '--strict')
    assert.equal(result.status, 1)
    assert.equal(result.stdout, '')
    assert.match(result.stderr, new RegExp('moon check --target ' + target))
  })
}
