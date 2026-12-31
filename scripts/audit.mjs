import {readFileSync} from 'node:fs'
import {audit_json} from '../dist/engine.mjs'
try {
  const path=process.argv[2]
  if(process.argv.length>3) throw new Error('Usage: node scripts/audit.mjs [input.json|-]')
  const r=JSON.parse(audit_json(readFileSync(path&&path!=='-'?path:0,'utf8')))
  console.log(JSON.stringify(r,null,2))
  process.exitCode=r.fatal.length?2:r.events.some(x=>x.status==='rejected')?1:0
} catch (e) {
  console.error(e.message)
  process.exitCode=2
}
