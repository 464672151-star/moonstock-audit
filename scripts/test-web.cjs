const {JSDOM,VirtualConsole}=require('jsdom')
const assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path')
const errors=[]
const vc=new VirtualConsole()
vc.on('jsdomError',e=>errors.push(e))
const html=fs.readFileSync(path.join(__dirname,'../dist/moonstock.html'),'utf8')
const dom=new JSDOM(html,{runScripts:'dangerously',virtualConsole:vc})
const doc=dom.window.document,$=id=>doc.getElementById(id)
assert.match($('status').textContent,/review required/)
assert.match($('report').textContent,/Physical counts/)
assert.match($('report').textContent,/West525/)
assert.equal($('download').disabled,false)
$('source').value='broken';$('source').dispatchEvent(new dom.window.Event('input'))
assert.equal($('report').textContent,'')
assert.equal($('download').disabled,true)
$('run').click();assert.match($('report').textContent,/Invalid input JSON/)
$('example').click();assert.equal($('download').disabled,false)
const data=JSON.parse($('source').value)
data.opening[0].sku='<b>TEST</b>';data.movements=[]
$('source').value=JSON.stringify(data);$('run').click()
assert.match($('report').textContent,/<b>TEST<\/b>/)
assert.equal($('report').querySelectorAll('b').length,0)
$('source').value='{"as_of":20261231,"opening":[],"movements":[]}';$('run').click()
assert.match($('status').textContent,/no rejected movements/)
assert.equal($('download').disabled,false)
let exported
dom.window.URL.createObjectURL=b=>{exported=b;return 'blob:mock'}
dom.window.URL.revokeObjectURL=()=>{}
dom.window.HTMLAnchorElement.prototype.click=function(){assert.equal(this.download,'moonstock-report.json')}
$('download').click();assert.ok(exported.size>0)
assert.deepEqual(errors,[])
dom.window.close()
console.log('Offline DOM smoke: sample, edit/reset, invalid import, safe rendering, export, and clean audit passed.')
