// Count tracked MoonBit source, omitting empty and comment-only lines.
// Generated interfaces, JavaScript, Markdown and build output are excluded.
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
const totals = { core: 0, report: 0, table: 0, tests: 0, examples: 0 }
const files = execFileSync('git', ['ls-files','-z','*.mbt'], {encoding:'utf8'})
for (const path of files.split('\0').filter(Boolean)) {
  const kind = /_(wb)?test\.mbt$/.test(path) ? 'tests'
    : path.startsWith('examples/') ? 'examples'
    : path.startsWith('report/') ? 'report'
    : path.startsWith('table/') ? 'table' : 'core'
  const lines = readFileSync(path,'utf8').split(/\r?\n/)
  totals[kind] += lines.filter(line => line.trim() && !line.trimStart().startsWith('//')).length
}
console.table(totals)
console.log('Library',totals.core + totals.table + totals.report)
