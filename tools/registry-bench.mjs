// Every method returns serialized license counts for the same UTC interval.
// Time the hot path separately from the one-time in-memory setup.
import assert from 'node:assert/strict'
import { DatabaseSync } from 'node:sqlite'

function buildSqlite(rows) {
  const db = new DatabaseSync(':memory:')
  db.exec('CREATE TABLE releases(day INTEGER, license TEXT); BEGIN')
  const insert = db.prepare('INSERT INTO releases VALUES (?, ?)')
  for (const [day, license] of rows) insert.run(day, license)
  db.exec('COMMIT; CREATE INDEX by_day ON releases(day, license)')
  const statement = db.prepare(`
    SELECT license, COUNT(*) AS n FROM releases
    WHERE day >= ? AND day < ? GROUP BY license
  `)
  const query = (lo, hi) => {
    const bins = Object.fromEntries(statement.all(lo, hi).map(r => [r.license, r.n]))
    return JSON.stringify({bins})
  }
  return {query, close: () => db.close()}
}

// Check all four paths against a third implementation outside the timer.
function countByLicense(rows, [lo, hi]) {
  const bins = new Map()
  for (const [day, license] of rows) {
    if (day >= lo && day < hi) bins.set(license, (bins.get(license) ?? 0) + 1)
  }
  return Object.fromEntries(bins)
}

const edits = 40
const trials = 8
function run(query, ranges, expected, count) {
  query(...ranges.at(-1))
  const outputs = new Array(count)
  const start = performance.now()
  for (let i = 0; i < count; i++) outputs[i] = query(...ranges[i % ranges.length])
  const us = (performance.now() - start) * 1000 / count
  let scans = 0
  for (let i = 0; i < count; i++) {
    const result = JSON.parse(outputs[i])
    assert.deepEqual(result.bins, expected[i % ranges.length])
    if (result.scan) scans++
  }
  return {us, scans}
}

function median(times) {
  times.sort((a, b) => a - b)
  const mid = times.length / 2
  return Number(((times[mid - 1] + times[mid]) / 2).toFixed(1))
}

export function compare(rows, period) {
  const start = performance.now()
  const edit = globalThis.createReleaseQuery(JSON.stringify(rows))
  const ready = performance.now()
  const sql = buildSqlite(rows)
  const setupMs = {
    moonbit: Number((ready - start).toFixed(2)),
    sqlite: Number((performance.now() - ready).toFixed(2))
  }
  const methods = ['indexed', 'scan', 'auto', 'sqlite']
  const queries = [0, 1, 2].map(mode => (a, b) => edit(a, b, mode))
  queries.push(sql.query)

  const date = new Date(period + '-01T00:00:00Z')
  const first = date.getTime() / 86400000
  date.setUTCMonth(date.getUTCMonth() + 1)
  const next = date.getTime() / 86400000
  const jan = Date.parse(period.slice(0, 4) + '-01-01T00:00:00Z') / 86400000
  const week = [first, first + 7], shift = [first + 1, first + 8], year = [jan, next]
  const cases = {narrow: [week, shift], wide: [year, week], mixed: [week, shift, year, shift]}
  const results = {}
  for (const [name, ranges] of Object.entries(cases)) {
    const expected = ranges.map(pair => countByLicense(rows, pair))
    const samples = methods.map(() => [])
    let autoScans = 0
    for (const query of queries) run(query, ranges, expected, 16)
    // Every method occupies every position twice.
    for (let i = 0; i < trials; i++) {
      for (let j = 0; j < queries.length; j++) {
        const k = (i + j) % queries.length
        const {us, scans} = run(queries[k], ranges, expected, edits)
        samples[k].push(us)
        if (methods[k] === 'auto') autoScans += scans
      }
    }
    results[name] = {
      rows: expected.map(bins => Object.values(bins).reduce((a, b) => a + b, 0)),
      medianUs: Object.fromEntries(methods.map((m, i) => [m, median(samples[i])])),
      autoScans, autoEdits: trials * edits
    }
  }
  sql.close()
  return {node: process.version, setupMs, trials, edits, results}
}
