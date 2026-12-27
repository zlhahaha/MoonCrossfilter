// Compile the same source displayed in the quickstart and verify its output.
import { readFileSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import assert from 'node:assert/strict'

const normalize = text => text.trim().replaceAll('\r\n', '\n')
const read = path => normalize(readFileSync(path, 'utf8'))
const fenced = [...read('README.md').matchAll(/^```(moonbit|text)\n([\s\S]*?)^```/gm)]
const [manifest, source, expected] = fenced.map(match => normalize(match[2]))
assert.equal(manifest, read('examples/shop/moon.pkg'), 'Quickstart manifest has drifted')
assert.equal(source, read('examples/shop/main.mbt'), 'Quickstart source has drifted')
const output = execFileSync('moon', ['run', 'examples/shop'], {encoding:'utf8'})
assert.equal(normalize(output), expected, 'Quickstart output has drifted')
console.log(output)
