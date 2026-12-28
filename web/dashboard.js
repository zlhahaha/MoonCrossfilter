const by = id => document.getElementById(id)
const lo = by('lo'), hi = by('hi'), bars = by('bars'), tip = by('tip')
const fmt = n => n.toLocaleString('zh-CN')
const names = [['北区','南区','东区','西区'], ['咖啡','茶','可可']]
const masks = [0, 0]
const ranges = document.querySelectorAll('[data-days]')
const groups = names.map((keys, j) => keys.map((key, i) => {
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
  const [count,sum,touched,...data] = querySales(...masks,l,h).split(',').map(Number)
  by('count').textContent = fmt(count)
  by('sum').textContent = fmt(sum)
  by('avg').textContent = count ? (sum/count).toFixed(2) : '—'
  by('delta').textContent = fmt(touched)
  by('period').textContent = l === h ? l+' 日' : l+' – '+h+' 日'
  by('status').textContent = names.map((keys,j) =>
    keys.filter((_,i) => masks[j] & (1<<i)).join('、') || ['全部地区','全部商品'][j]
  ).join('  /  ') + '  /  ' + (h-l+1) + ' 天'
  groups.forEach((buttons,j) => {
    const values = data.splice(0,buttons.length), peak = Math.max(1,...values)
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
    const hash = masks[0] || masks[1] || l!==1 || h!==30 ? '#'+[...masks,l,h].join('-') : ''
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
window.onhashchange = restore
restore()
