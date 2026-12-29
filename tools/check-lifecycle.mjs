import assert from 'node:assert/strict'

assert.ok(global.gc, 'Run with node --expose-gc')
const binary = new URL('../_build/js/release/build/examples/lifecycle/lifecycle.js', import.meta.url)
await import(binary.href)
function measure(rows) {
  assert.equal(globalThis.runLifecycle(rows), rows)
  global.gc()
  global.gc()
  return process.memoryUsage().heapUsed / 1048576
}

const cycles = Number(process.argv[2] ?? 4)
assert.ok(Number.isSafeInteger(cycles) && cycles > 0)
measure(2000)
const baseline = measure(16)
console.log('V8 heap after GC (MiB), baseline', baseline.toFixed(2))
for (let i = 0; i < cycles; i++) {
  const large = measure(50000)
  const small = measure(16)
  console.log('cycle', i + 1, 'large', large.toFixed(2), 'small', small.toFixed(2))
  // A deliberately loose guard against retaining most of the old batch.
  // Allow runtime metadata to grow independently of the source size.
  assert.ok(small - baseline < (large - baseline) / 2 + 4,
    'Over half the source heap remains after switching to 16 rows')
}
