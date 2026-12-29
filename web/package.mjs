import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import vm from 'node:vm'
const file='../_build/js/release/build/examples/dashboard/dashboard.js'
const read=path=>readFileSync(new URL(path,import.meta.url),'utf8')
const js=read(file)
const context={}
vm.runInNewContext(js,context)
const query=context.querySales
const base=query(0,0,1,30)
assert.deepEqual([base.count,base.cents,base.touched],[12000,'27605100',0])
const north=query(1,0,1,30)
assert.equal(north.count,base.regions[0])
assert.deepEqual(north.regions,base.regions)
assert.ok(north.scan)
const windowed=query(1,2,6,14)
assert.equal(windowed.count,windowed.days.slice(5,14).reduce((a,b)=>a+b))
assert.equal(query(1,2,6,14).touched,0)
assert.equal(query(1,2,7,14).scan,false)
const orders=[
  {region:'East', item:'Tea', day:1, amount:'12.50'},
  {region:'East', item:'Tea', day:3, amount:'-1.20'},
  {region:'West', item:'Cafe', day:4, amount:'0.01'}
]
assert.ok(Array.isArray(context.loadSales(JSON.stringify(orders))))
assert.equal(query(1,0,1,30).cents,'1130')
for(const invalid of ['[]','[',...[
  {day:31},{item:''},{amount:'1.001'},{amount:'1000000.01'},{unexpected:1}
].map(patch=>JSON.stringify([...orders,{...orders[0],...patch}]))]){
  assert.equal(typeof context.loadSales(invalid),'string')
  assert.deepEqual(JSON.parse(context.exportSales()),orders.slice(0,2))
}
const empty=query(1,2,1,30)
assert.equal(empty.count,0)
assert.equal(empty.cents,'0')
assert.equal(empty.days.length,30)
assert.equal(context.exportSales(),'[]')
context.loadSales('',true)
assert.equal(query(0,0,1,30).count,12000)
const src='<script src="'+file+'"></script>'
const template=read('index.html')
assert.ok(template.includes(src))
const inline=js=>'<script>\n'+js.replace(/<\\?\/script/gi,'<\\/script')+'\n</script>'
const html=template.replace(src,()=>inline(js))
  .replace('<script src="dashboard.js"></script>',()=>inline(read('dashboard.js')))
assert.ok(!html.includes('<script src='))
writeFileSync(new URL('../_build/demo.html',import.meta.url),html)
