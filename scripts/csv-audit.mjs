import {readFileSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'
import {audit_json} from '../dist/engine.mjs'

// Strict CSV with UTF-8 BOM, CRLF/LF, quoted fields, and escaped quotes.
// Do not coerce identifiers or quantities through floating-point numbers.
export function parseCsv(text) {
  if (text.startsWith('\uFEFF')) text = text.slice(1)
  const rows = []
  let fields = [], field = '', state = 'start', record = 1
  const fail = msg => { throw new Error('CSV record '+record+': '+msg) }
  const endField = () => { fields.push(field); field = ''; state = 'start' }
  const endRow = () => { endField(); rows.push(fields); fields = []; record++ }
  for (let i=0; i<text.length; i++) {
    const c = text[i]
    if (state === 'quoted') {
      if (c === '"') {
        if (text[i+1] === '"') { field += '"'; i++ }
        else state = 'closed'
      } else field += c
      continue
    }
    if (c === ',') { endField(); continue }
    if (c === '\r' || c === '\n') {
      if (c === '\r' && text[i+1] === '\n') i++
      endRow()
      continue
    }
    if (state === 'closed') fail('unexpected character after closing quote')
    if (c === '"') {
      if (state !== 'start') fail('unexpected quote in unquoted field')
      state = 'quoted'
    } else { state = 'plain'; field += c }
  }
  if (state === 'quoted') fail('unterminated quoted field')
  if (state !== 'start' || field || fields.length) endRow()
  if (rows.length === 0) throw new Error('CSV has no header')
  return rows
}

const openingColumns = ['sku','location','quantity','threshold','target']
const movementColumns = ['id','day','sequence','sku','kind','from','to','quantity']

function readTable(text, columns, label) {
  const [header, ...rows] = parseCsv(text)
  if (header.length !== columns.length || new Set(header).size !== header.length ||
      columns.some(name => !header.includes(name))) {
    throw new Error(label+': expected exactly these column names in any order: '+columns.join(', '))
  }
  const indexes = columns.map(name => header.indexOf(name))
  return rows.map((row,i) => {
    if (row.length !== header.length) throw new Error(label+' record '+(i+2)+': expected '+header.length+' fields, got '+row.length)
    return Object.fromEntries(columns.map((name,j)=>[name,row[indexes[j]]]))
  })
}

function dateNumber(value, label) {
  if (!/^\d{8}$/.test(value) && !/^\d{4}-\d{2}-\d{2}$/.test(value))
    throw new Error(label+': use YYYYMMDD or YYYY-MM-DD')
  return Number(value.replaceAll('-',''))
}
function sequenceNumber(value,label) {
  if (!/^\d+$/.test(value) || value.length > 10 || BigInt(value)>2147483647n)
    throw new Error(label+': sequence must be a nonnegative signed Int32')
  return Number(value)
}
export function importLedger(openCsv, moveCsv, asOf) {
  const opening=readTable(openCsv,openingColumns,'Opening CSV')
  const movements=readTable(moveCsv,movementColumns,'Movements CSV').map((m,i)=>({
    ...m, day:dateNumber(m.day,'Movements CSV record '+(i+2)+' day'),
    sequence:sequenceNumber(m.sequence,'Movements CSV record '+(i+2))
  }))
  return {as_of:dateNumber(asOf,'Audit date'),opening,movements}
}
export function auditCsv(openCsv,moveCsv,asOf) {
  return JSON.parse(audit_json(JSON.stringify(importLedger(openCsv,moveCsv,asOf))))
}
if (process.argv[1] && resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  try {
    const [opening,movements,asOf,...extra] = process.argv.slice(2)
    if (!opening || !movements || !asOf || extra.length)
      throw new Error('Usage: node scripts/csv-audit.mjs opening.csv movements.csv YYYY-MM-DD')
    const r=auditCsv(readFileSync(opening,'utf8'),readFileSync(movements,'utf8'),asOf)
    console.log(JSON.stringify(r,null,2))
    process.exitCode=r.fatal.length?2:r.events.some(x=>x.status==='rejected')?1:0
  } catch (e) { console.error(e.message); process.exitCode=2 }
}
