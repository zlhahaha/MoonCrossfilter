// Read the local Mooncakes index. No source archives or descriptions are loaded
// into the engine. Only aggregate counts are printed.
import { execFileSync } from 'node:child_process'
import { join } from 'node:path'
import { homedir } from 'node:os'
import { DatabaseSync } from 'node:sqlite'
import assert from 'node:assert/strict'
import '../_build/js/release/build/examples/registry/registry.js'

const [period, license = 'Apache-2.0', root = join(process.env.MOON_HOME || join(homedir(), '.moon'), 'registry', 'index')] = process.argv.slice(2).filter(arg => arg !== '--bench')
if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(period ?? '')) {
  throw Error('Usage: node tools/registry-report.mjs YYYY-MM [license] [index-directory] [--bench]')
}
const month = Number(period.replace('-', ''))
const rows = []
const days = process.argv.includes('--bench') ? [] : null
let yanked = 0, undated = 0

// Use the committed tree, not the working directory. Two module names
// differing only by case can otherwise address the same file on Windows.
function git(args,input) {
  return execFileSync('git',['-C',root,...args],{input,maxBuffer:256*1024*1024})
}
const revision = git(['rev-parse','HEAD']).toString().trim()
const tree = git(['ls-tree','-rz',revision,'--','user']).toString().split('\0')
const ids = tree.filter(line => line.endsWith('.index')).map(line => line.split('\t')[0].split(' ')[2])
assert.ok(ids.length, 'No index entries. Run moon update first.')
for (let start=0; start<ids.length; start+=256) {
  const chunk = ids.slice(start,start+256)
  const data = git(['cat-file','--batch'],chunk.join('\n')+'\n')
  let pos = 0
  for (const id of chunk) {
    const nl = data.indexOf(10,pos)
    const [hash,kind,size] = data.toString('ascii',pos,nl).split(' ')
    assert.ok(hash === id && kind === 'blob' && Number.isSafeInteger(Number(size)))
    const end = nl + 1 + Number(size)
    readIndex(data.toString('utf8',nl+1,end))
    pos = end+1
  }
}
function readIndex(input) {
  for (const line of input.split(/\r?\n/)) {
    if (!line.trim()) continue
    const entry = JSON.parse(line)
    if (entry.yanked) { yanked++; continue }
    if (!entry.created_at) { undated++; continue }
    const date = new Date(entry.created_at)
    if (!entry.name || !Number.isFinite(date.getTime()))
      throw Error('Missing module name or invalid timestamp')
    const m = date.getUTCFullYear()*100 + date.getUTCMonth()+1
    const license = entry.license || '(unspecified)'
    rows.push({name:entry.name, month:m, license})
    days?.push([Math.floor(date.getTime() / 86400000), license])
  }
}
assert.ok(rows.length, 'Empty Mooncakes index. Run moon update first.')
const report = JSON.parse(globalThis.registryActivity(JSON.stringify(rows), month, license))
assert.ok(report, 'MoonBit rejected the registry input')

// A separate SQL GROUP BY counts every module before ranking it.
// Compute the 95th rank with integer arithmetic, including exact knots.
const db = new DatabaseSync(':memory:')
db.exec('CREATE TABLE releases(name TEXT, license TEXT)')
const insert = db.prepare('INSERT INTO releases VALUES (?,?)')
for (const row of rows) if (row.month === month) insert.run(row.name,row.license)
function expected(filter) {
  const query = db.prepare('SELECT COUNT(*) AS n FROM releases WHERE ? IS NULL OR license = ? GROUP BY name ORDER BY n')
  const counts = query.all(filter,filter).map(r => r.n)
  const modules = counts.length
  const p95 = modules ? counts[Math.floor((95*modules+99)/100)-1] : null
  return {versions:counts.reduce((a,b)=>a+b,0),modules,p95}
}
assert.deepEqual(report.all,expected(null))
assert.deepEqual(report.selected,expected(license))
const bins = db.prepare('SELECT license, COUNT(*) AS n FROM releases GROUP BY license').all()
assert.deepEqual(report.licenses,Object.fromEntries(bins.map(r => [r.license,r.n])))
db.close()
const result = {
  revision, period, license, sourceRows: rows.length, yanked, undated,
  all: report.all, selected: report.selected, licenseGroups: bins.length, sqlite: 'passed'
}

if (days) {
  const { compare } = await import('./registry-bench.mjs')
  result.benchmark = compare(days, period)
}
console.log(JSON.stringify(result, null, 2))
