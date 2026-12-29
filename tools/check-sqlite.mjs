// Run the same release binary as the dashboard. SQLite has its own
// unindexed source table and computes each answer from scratch.
import { DatabaseSync } from 'node:sqlite'
import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
import vm from 'node:vm'

const binary = new URL('../_build/js/release/build/examples/dashboard/dashboard.js', import.meta.url)
const app = {}
vm.runInNewContext(readFileSync(binary, 'utf8'), app)
const db = new DatabaseSync(':memory:')
db.exec('CREATE TABLE orders (region TEXT, item TEXT, day INTEGER, cents INTEGER)')
const insert = db.prepare('INSERT INTO orders VALUES (?, ?, ?, ?)')
let seed = 260429
function random(n) {
  seed = seed * 48271 % 2147483647
  return seed % n
}
const source = Array.from({length:4096}, (_, i) => {
  const region = '区' + random(8)
  // Different catalogs make some otherwise valid combinations impossible.
  const item = '商品' + (random(3) + (Number(region.slice(1)) % 2) * 3)
  const day = random(29) + 1 // Deliberately leave day 30 empty.
  const cents = i % 11 === 0 ? -random(5000) : random(12000)
  insert.run(region, item, day, cents)
  return {region, item, day, amount:(cents / 100).toFixed(2)}
})
const domains = ['region', 'item'].map(key => [...new Set(source.map(r => r[key]))])
const labels = app.loadSales(JSON.stringify(source))
assert.deepEqual(Array.from(labels, values => Array.from(values)), domains)

// Only the public bit selection is translated here. SQL uses text
// membership, inclusive date bounds, ordinary GROUP BY and integer SUM.
function predicate([a,p,l,h]) {
  const choices = domains.map((values, i) => {
    const selected = values.filter((_, j) => [a,p][i] & (1 << j))
    return JSON.stringify(selected.length ? selected : values)
  })
  return [...choices, l, h]
}
const clauses = [
  'region IN (SELECT value FROM json_each(?))',
  'item IN (SELECT value FROM json_each(?))',
  'day BETWEEN ? AND ?'
]
const where = clauses.join(' AND ')
const total = db.prepare('SELECT COUNT(*) AS n, COALESCE(SUM(cents),0) AS cents FROM orders WHERE ' + where)
const selected = db.prepare('SELECT rowid FROM orders WHERE ' + where + ' ORDER BY rowid')
const sqlGroups = ['region','item','day'].map((key, i) => {
  const other = clauses.filter((_, j) => i !== j).join(' AND ')
  return db.prepare('SELECT ' + key + ' AS k, COUNT(*) AS n FROM orders WHERE ' + other + ' GROUP BY ' + key)
})
const flags = clauses.map((expr,i) => '(' + expr + ') AS f' + i).join(',')
const changes = db.prepare([
  'WITH old AS (SELECT rowid AS id,' + flags + ' FROM orders),',
  'fresh AS (SELECT rowid AS id,' + flags + ' FROM orders)',
  'SELECT SUM(old.f0 != fresh.f0 OR old.f1 != fresh.f1 OR old.f2 != fresh.f2) AS touched,',
  'SUM((fresh.f0 AND fresh.f1 AND fresh.f2) AND NOT (old.f0 AND old.f1 AND old.f2)) AS entered,',
  'SUM((old.f0 AND old.f1 AND old.f2) AND NOT (fresh.f0 AND fresh.f1 AND fresh.f2)) AS exited',
  'FROM old JOIN fresh USING(id)'
].join(' '))

const all = [0,0,1,30]
let prev = all, empty = 0, scans = 0, recoveries = 0
const cases = [all, [1,2,6,14], [1,2,6,14], [1,2,7,14], [0,0,30,30]]
for (let i=0; i<250; i++) {
  const x = random(30)+1, y = random(30)+1
  if (i % 5 === 0) {
    const [a,p,l,h] = cases.at(-1)
    cases.push([a,p, l < h ? l+1 : l-1 || 1, h])
  } else if (i % 5 === 1) {
    cases.push([1 << random(8),1 << random(6),x,x])
  } else {
    cases.push([random(256),random(64),Math.min(x,y),Math.max(x,y)])
  }
}
cases.push(all)
for (const [step, next] of cases.entries()) {
  const context = 'step ' + step + ' ' + JSON.stringify({prev, next})
  const actual = app.querySales(...next)
  const params = predicate(next)
  const expected = total.get(...params)
  const diff = changes.get(...predicate(prev), ...params)
  assert.equal(actual.count, expected.n, context)
  assert.equal(actual.cents, String(expected.cents), context)
  for (const key of ['touched','entered','exited']) assert.equal(actual[key],diff[key],context + ' ' + key)
  for (const [i, key] of ['regions','items','days'].entries()) {
    const args = params.filter((_, j) => Math.min(j,2) !== i)
    const counts = new Map(sqlGroups[i].all(...args).map(row => [row.k,row.n]))
    const keys = domains[i] ?? Array.from({length:30}, (_, j) => j+1)
    assert.deepEqual(Array.from(actual[key]), keys.map(k => counts.get(k) ?? 0), context + ' ' + key)
  }
  if (step % 16 === 0 || expected.n === 0) {
    const rows = selected.all(...params).map(r => source[r.rowid-1])
    assert.deepEqual(JSON.parse(app.exportSales()), rows, context + ' exported rows')
  }
  if (expected.n === 0) {
    empty++
    assert.ok(actual.recovery.length, context + ' suggestions')
    for (const [clear, n] of actual.recovery) {
      const edit = next.map((value,i) => clear.includes(['area','item','day','day'][i]) ? all[i] : value)
      assert.equal(n,total.get(...predicate(edit)).n,context + ' recovery')
      recoveries++
    }
  }
  if (actual.scan) scans++
  prev = next
}
assert.ok(empty > 0 && scans > 0 && scans < cases.length)
console.log('SQLite',db.prepare('SELECT sqlite_version() AS v').get().v,
  {rows:source.length,steps:cases.length,scans,empty,recoveries})
db.close()
