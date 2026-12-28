import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import vm from 'node:vm'
const file='../_build/js/release/build/examples/dashboard/dashboard.js'
const read=path=>readFileSync(new URL(path,import.meta.url),'utf8')
const js=read(file)
const context={}
vm.runInNewContext(js,context)
const query=(...args)=>context.querySales(...args).split(',').map(Number)
const base=query(0,0,1,30)
assert.deepEqual(base.slice(0,3),[12000,276051,0])
const north=query(1,0,1,30)
assert.equal(north[0],base[3])
assert.deepEqual(north.slice(3,7),base.slice(3,7))
const windowed=query(1,2,6,14)
assert.equal(windowed[0],windowed.slice(15,24).reduce((a,b)=>a+b))
assert.equal(query(1,2,6,14)[2],0)
const src='<script src="'+file+'"></script>'
const template=read('index.html')
assert.ok(template.includes(src))
const inline=js=>'<script>\n'+js.replace(/<\\?\/script/gi,'<\\/script')+'\n</script>'
const html=template.replace(src,()=>inline(js))
  .replace('<script src="dashboard.js"></script>',()=>inline(read('dashboard.js')))
assert.ok(!html.includes('<script src='))
writeFileSync(new URL('../_build/demo.html',import.meta.url),html)
