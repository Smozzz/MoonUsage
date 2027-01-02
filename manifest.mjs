// Only inspect declarations relevant to running an isolated analysis. Moon
// checks the full grammar. A comment or a quoted value is never a declaration.
const hooks = new Set(['pre-build', 'pre_build', 'rule', 'dev_build', 'dev-build'])

export function checkManifest(path, source) {
  const hookError = 'Build hooks are unsupported: ' + path
  if (path.endsWith('.json')) {
    if (path === 'moon.mod.json') throw Error('Expected a single moon.mod')
    const pkg = JSON.parse(source.replace(/^\uFEFF/, ''))
    if (Object.keys(pkg).some(key => hooks.has(key))) throw Error(hookError)
    return
  }

  // Consume each quoted token intact, including escaped quotes and URLs.
  // Keep the quotes so that e.g. "import" cannot be mistaken for a keyword.
  const tokens = (source.match(/\/\/[^\r\n]*|"(?:[^"\\\r\n]|\\[^\r\n])*"|[\w-]+|\S/g) ?? [])
    .filter(token => !token.startsWith('//'))
  let depth = 0
  let options = false
  for (let i = 0; i < tokens.length; i++) {
    const word = tokens[i]
    const next = tokens[i + 1]
    if (word === '"' || (word === '/' && next === '*')) {
      throw Error('Unsupported string or comment in ' + path)
    }
    if (depth === 0) {
      // Package imports name other packages, often in this module. Only a
      // non-empty module import block declares external dependencies.
      if (path === 'moon.mod' && word === 'import' && next === '{' && tokens[i + 2] !== '}') {
        throw Error('This version supports modules without external imports')
      }
      if (hooks.has(word) && (next === '(' || next === '=')) throw Error(hookError)
      options = word === '(' && tokens[i - 1] === 'options'
    } else if (depth === 1 && options && next === ':') {
      // Check only option keys, not file names in a nested target map.
      const key = word.startsWith('"') ? JSON.parse(word) : word
      if (hooks.has(key)) throw Error(hookError)
    }
    if ('({['.includes(word)) depth++
    if (')}]'.includes(word)) depth--
  }
}
