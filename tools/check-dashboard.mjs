import {mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {pathToFileURL} from 'node:url'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'

// Exercise the actual packaged HTML in a fresh browser profile.
function exercise() {
  const get = id => document.getElementById(id)
  const count = () => Number(get('count').textContent.replaceAll(',', ''))
  const check = (ok, step) => {
    if (!ok) throw Error(step)
    document.body.dataset.step = step
  }
  check(count() === 12000 && get('bars').children.length === 30, 'initial')
  const north = get('regions').firstElementChild
  north.click()
  check(count() === 3009 && north.getAttribute('aria-pressed') === 'true', 'north')
  const tea = get('items').children[1]
  const expected = Number(tea.lastChild.textContent.replaceAll(',', ''))
  tea.click()
  check(count() === expected && expected > 0 && expected < 3009, 'tea')
  for (const [key, value] of [['lo', 6], ['hi', 14]]) {
    get(key).value = value
    get(key).dispatchEvent(new Event('input'))
  }
  const days = document.querySelectorAll('#bars i:not(.off)')
  const total = Array.from(days, day => Number(day.title.match(/\d+/g)[1]))
    .reduce((sum, n) => sum + n, 0)
  check(days.length === 9 && count() === total && total > 0 && total < expected, 'range')
  get('sample').click()
  check(count() === total && get('lo').value === '6', 'sample')
  document.querySelector('[data-days="7"]').click()
  check(get('lo').value === '24' && get('hi').value === '30', 'week')
  switchData(JSON.stringify([
    {region:'East',item:'Tea',day:1,amount:'12.50'},
    {region:'East',item:'Tea',day:2,amount:'-2.50'},
    {region:'West',item:'Water',day:30,amount:'0.05'}
  ]),false)
  check(count() === 3 && get('sum').textContent === '10.05' && get('share').hidden, 'import')
  get('regions').firstElementChild.click()
  get('items').lastElementChild.click()
  check(count() === 0 && get('download').disabled, 'empty')
  get('empty').firstElementChild.click()
  check(count() === 2 && get('sum').textContent === '10', 'recover')
  switchData('[{}]',false)
  check(get('message').textContent && JSON.parse(exportSales()).length === 2, 'rollback')
  get('builtin').click()
  check(count() === 12000 && !get('share').hidden, 'restore')
  get('sample').click()
  get('reset').click()
  check(count() === 12000 && !document.querySelector('.pick[aria-pressed=true], #bars .off'), 'reset')
}

const dir = mkdtempSync(join(tmpdir(), 'mooncrossfilter-'))
try {
  const file = join(dir, 'test.html')
  const html = readFileSync(new URL('../_build/demo.html', import.meta.url), 'utf8')
  writeFileSync(file, html.replace('</html>', () => '<script>(' + exercise + ')()</script></html>'))
  const dom = execFileSync(process.env.CHROME_BIN || 'google-chrome', [
    '--headless', '--disable-gpu', '--user-data-dir=' + join(dir, 'profile'),
    '--dump-dom', pathToFileURL(file).href,
  ], {encoding: 'utf8', timeout: 30000, stdio: ['ignore','pipe','inherit']})
  const step = dom.match(/<body[^>]*data-step="([^"]+)"/)?.[1]
  assert.equal(step, 'reset', 'Last successful dashboard step: ' + step)
  console.log('Dashboard interaction passed')
} finally {
  rmSync(dir, {recursive: true, force: true, maxRetries: 5})
}
