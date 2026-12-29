const by = id => document.getElementById(id)
const lo = by('lo'), hi = by('hi'), bars = by('bars'), tip = by('tip')
const fmt = n => n.toLocaleString('zh-CN')
let names = [['北区','南区','东区','西区'], ['咖啡','茶','可可']]
const masks = [0, 0]
const ranges = document.querySelectorAll('[data-days]')
let local = false
function renderGroups() {
  by('regions').replaceChildren()
  by('items').replaceChildren()
  by('items').classList.toggle('dense', names[1].length > 3)
  return names.map((keys, j) => keys.map((key, i) => {
    const button = document.createElement('button')
    button.className = 'pick'
    const label = document.createElement('span')
    label.textContent = key
    const track = document.createElement('span')
    track.className = 'track'
    button.append(label, track, document.createElement('span'))
    button.onclick = () => { masks[j] ^= 1 << i; draw() }
    by(j ? 'items' : 'regions').append(button)
    return button
  }))
}
let groups = renderGroups()

for (const day of [1,5,10,15,20,25,30]) {
  const tick = document.createElement('span')
  tick.textContent = day
  tick.style.gridColumn = day
  document.querySelector('.ticks').append(tick)
}
const columns = Array.from({length:30}, () => bars.appendChild(document.createElement('i')))
const scale = [0,1,2].map(i => {
  const mark = document.createElement('span')
  mark.style.bottom = 50*i + '%'
  document.querySelector('.axis').append(mark)
  return mark.appendChild(document.createElement('em'))
})

function draw() {
  const l = +lo.value, h = +hi.value
  const result = querySales(...masks,l,h)
  const {count,touched,entered,exited,days:data} = result
  const cents = Number(result.cents)
  const sum = cents / 100
  by('engine').textContent = touched === 0 ? '匹配状态未变化' : (result.scan ? '顺序扫描' : '索引更新')
  by('flow').textContent = '进入 ' + fmt(entered) + ' 单  ·  退出 ' + fmt(exited) + ' 单'
  const empty = by('empty')
  empty.hidden = count !== 0
  empty.replaceChildren()
  if (!count) {
    empty.append('当前无匹配')
    const labels = {area:'地区', item:'商品', day:'日期'}
    for (const [clear, recovered] of result.recovery.slice(0,3)) {
      const btn = document.createElement('button')
      btn.textContent = '放宽' + clear.map(k=>labels[k]).join('和') + ' · 找回 ' + fmt(recovered) + ' 单'
      btn.onclick = () => select(
        clear.includes('area') ? 0 : masks[0],
        clear.includes('item') ? 0 : masks[1],
        clear.includes('day') ? 1 : l,
        clear.includes('day') ? 30 : h
      )
      empty.append(btn)
    }
  }
  by('download').disabled = count === 0
  by('count').textContent = fmt(count)
  by('sum').textContent = fmt(sum)
  by('avg').textContent = count ? (Math.sign(cents) * Math.round(Math.abs(cents)/count)/100).toFixed(2) : '—'
  by('delta').textContent = fmt(touched)
  for (const id of ['sum', 'avg']) {
    by(id).classList.toggle('long', by(id).textContent.length > 9)
  }
  by('period').textContent = l === h ? l+' 日' : l+' – '+h+' 日'
  by('status').textContent = names.map((keys,j) =>
    keys.filter((_,i) => masks[j] & (1<<i)).join('、') || ['全部地区','全部商品'][j]
  ).join('  /  ') + '  /  ' + (h-l+1) + ' 天'
  groups.forEach((buttons,j) => {
    const values = (j ? result.items : result.regions), peak = Math.max(1,...values)
    buttons.forEach((button,i) => {
      button.setAttribute('aria-pressed', Boolean(masks[j] & (1<<i)))
      button.style.setProperty('--w',100*values[i]/peak+'%')
      button.lastChild.textContent = fmt(values[i])
    })
  })
  const peak = Math.max(10, Math.ceil(Math.max(...data)/10)*10)
  scale.forEach((mark,i) => mark.textContent = peak*i/2)
  columns.forEach((bar,i) => {
    bar.style.height = 100*data[i]/peak+'%'
    bar.title = (i+1)+' 日 · '+data[i]+' 单'
    bar.classList.toggle('off',i+1<l || i+1>h)
  })
  ranges.forEach(btn => btn.setAttribute('aria-pressed', h===30 && l===31-Number(btn.dataset.days)))
  for (const input of [lo,hi]) {
    input.setAttribute('aria-valuetext',input.value+' 日')
    input.parentNode.style.setProperty('--'+input.id[0],100*(input.value-1)/29+'%')
  }
  lo.style.zIndex = l === 30 ? 2 : 1
  hi.style.zIndex = 1
  if (location.protocol !== 'file:') {
    const hash = !local && (masks[0] || masks[1] || l!==1 || h!==30) ? '#'+[...masks,l,h].join('-') : ''
    if (location.hash !== hash) history.replaceState(null,'',location.pathname+location.search+hash)
  }
}

function select(a,p,l,h) {
  masks[0] = a
  masks[1] = p
  lo.value = l
  hi.value = h
  draw()
}
function restore() {
  if (local) return
  const [a,p,l,h] = location.hash.slice(1).split('-').map(Number)
  if (/^#\d-\d-\d{1,2}-\d{1,2}$|^#1[0-5]-\d-\d{1,2}-\d{1,2}$/.test(location.hash)
      && p <= 7 && l >= 1 && l <= h && h <= 30) select(a,p,l,h)
  else select(0,0,1,30)
}
lo.oninput = () => { if (+lo.value > +hi.value) hi.value = lo.value; draw() }
hi.oninput = () => { if (+hi.value < +lo.value) lo.value = hi.value; draw() }
ranges.forEach(btn => btn.onclick = () => select(...masks,31-Number(btn.dataset.days),30))
by('reset').onclick = () => select(0,0,1,30)
by('sample').onclick = () => select(1,2,6,14)
by('share').onclick = async () => {
  const url = 'https://zlhahaha.github.io/MoonCrossfilter/#'+[...masks,lo.value,hi.value].join('-')
  try {
    await navigator.clipboard.writeText(url)
    by('share').textContent = '已复制'
    setTimeout(() => by('share').textContent = '复制链接',1800)
  } catch {
    window.prompt('复制当前筛选链接',url)
  }
}

// Use pointer capture so a drag can end beyond the plot boundary.
let anchor = null
function dayAt(event) {
  const box = bars.getBoundingClientRect()
  return Math.max(1,Math.min(30,1+Math.floor((event.clientX-box.left)*30/box.width)))
}
bars.onpointerdown = event => {
  if (!event.isPrimary || event.button !== 0) return
  bars.setPointerCapture(event.pointerId)
  anchor = dayAt(event)
}
bars.onpointermove = event => {
  if (!event.isPrimary) return
  const day = dayAt(event)
  tip.hidden = false
  tip.textContent = columns[day-1].title
  tip.style.left = Math.max(16, Math.min(84,100*(day-.5)/30))+'%'
  if (anchor !== null) {
    const l = Math.min(anchor,day), h = Math.max(anchor,day)
    if (+lo.value !== l || +hi.value !== h) select(...masks,l,h)
  }
}
bars.onpointerup = event => {
  if (anchor === null || !event.isPrimary) return
  const day = dayAt(event)
  if (+lo.value !== Math.min(anchor,day) || +hi.value !== Math.max(anchor,day))
    select(...masks,Math.min(anchor,day),Math.max(anchor,day))
  anchor = null
  tip.hidden = true
}
bars.onlostpointercapture = () => { anchor = null }
bars.onpointerleave = () => { tip.hidden = true }
function download(data, filename) {
  const link = document.createElement('a')
  link.href = URL.createObjectURL(new Blob([data], {type:'application/json'}))
  link.download = filename
  link.click()
  setTimeout(() => URL.revokeObjectURL(link.href), 30000)
}
by('download').onclick = () => download(exportSales(), 'matching-orders.json')
by('template').onclick = () => download(JSON.stringify([
  {region:'华东',item:'茶',day:1,amount:'12.50'},
  {region:'华东',item:'茶',day:2,amount:'-2.50'},
  {region:'华南',item:'咖啡',day:2,amount:'17.75'},
  {region:'华北',item:'可可',day:25,amount:'22.00'}
], null, 2), 'example-orders.json')
by('help').onclick = () => {
  by('format').hidden = !by('format').hidden
  by('help').setAttribute('aria-expanded', !by('format').hidden)
}
function switchData(input, builtin) {
  const result = loadSales(input, builtin)
  if (typeof result === 'string') {
    by('message').textContent = result + ' 已保留原数据和筛选。'
    return
  }
  local = !builtin
  names = result
  groups = renderGroups()
  by('message').textContent = ''
  by('sample').hidden = by('share').hidden = local
  by('builtin').hidden = !local
  select(0,0,1,30)
  by('source').textContent = (local ? '本地数据' : '示例数据') + ' · ' + by('count').textContent + ' 单'
}
by('open').onclick = () => by('file').click()
let serial = 0
by('builtin').onclick = () => { serial++; switchData('', true) }
by('file').onchange = async event => {
  const file = event.target.files[0]
  event.target.value = ''
  if (!file) return
  const request = ++serial
  if (file.size > 4*1024*1024) {
    by('message').textContent = '文件超过 4 MiB，已保留原数据和筛选。'
    return
  }
  try {
    const input = new TextDecoder('utf-8',{fatal:true}).decode(await file.arrayBuffer())
    if (request === serial) switchData(input, false)
  } catch {
    if (request === serial) by('message').textContent = '无法读取订单，请检查 UTF-8 编码及文件格式。'
  }
}
window.onhashchange = restore
restore()
