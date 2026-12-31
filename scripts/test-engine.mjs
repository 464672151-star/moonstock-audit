import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {audit_json} from '../dist/engine.mjs'
const engine=x=>JSON.parse(audit_json(JSON.stringify(x)))
const sample=JSON.parse(readFileSync(new URL('../examples/sample.json',import.meta.url),'utf8'))
const r=engine(sample)
assert.deepEqual(r.balances.map(b=>[b.sku,b.location,b.quantity,b.reorder]),[['BOX-01','East','17','0'],['TEA-01','East','13','0'],['TEA-01','West','5','25']])
assert.equal(r.applied,3);assert.equal(r.duplicate_rows,1);assert.equal(r.future_rows,1);assert.equal(r.counts[0].variance,'-1')
assert.equal(r.events.filter(e=>e.status==='rejected').length,1)
let seed=0xdecafbad
const rand=n=>{seed=(Math.imul(seed,1664525)+1013904223)>>>0;return (seed>>>8)%n}
for(let c=0;c<600;c++){
  let expected=[BigInt(rand(40)),BigInt(rand(40))];
  const opening=expected.map((q,i)=>({sku:'A',location:'W'+i,quantity:String(q),threshold:'5',target:'20'}))
  let applied=0, denied=0, future=0, duplicates=0
  const movements=[]
  for(let i=0;i<100;i++){
    let kind=['receive','issue','transfer','count'][rand(4)],from='W'+rand(2),to=from==='W0'?'W1':'W0',qty=BigInt(rand(25)+1),day=i>90?20270101:20261231
    if(kind==='receive'){to=from;from=''}
    if(kind==='issue'||kind==='count')to=''
    const m={id:'M'+i,sequence:i,day,sku:'A',kind,from,to,quantity:String(qty)}
    movements.push(m)
    if(day>20261231){future++;continue}
    if(i%7===0){movements.push({...m});duplicates++}
    const f=Number(from.slice(1)),t=Number(to.slice(1))
    if(kind==='receive'){expected[t]+=qty;applied++}else if(kind==='issue'||kind==='transfer'){
      if(expected[f]>=qty){expected[f]-=qty;if(kind==='transfer')expected[t]+=qty;applied++}else denied++
    }
  }
  const shuffled=movements.slice()
  for(let i=shuffled.length-1;i>0;i--){const j=rand(i+1);[shuffled[i],shuffled[j]]=[shuffled[j],shuffled[i]]}
  const result=engine({as_of:20261231,opening,movements:shuffled})
  assert.deepEqual(result.balances.map(b=>b.quantity),expected.map(String))
  assert.equal(result.applied,applied)
  assert.equal(result.events.filter(e=>e.status==='rejected').length,denied)
  assert.equal(result.future_rows,future)
  assert.equal(result.duplicate_rows,duplicates)
  assert.deepEqual(result,engine({as_of:20261231,opening,movements}))
}
console.log('Sample + 600 randomized 100-event ledgers against BigInt oracle and permutation checks passed.')
