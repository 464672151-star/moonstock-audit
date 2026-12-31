import {spawnSync} from 'node:child_process'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
const root=fileURLToPath(new URL('../', import.meta.url))
const ret=spawnSync('moon',['build','js_api','--target','js','--release','--deny-warn'],{cwd:root,stdio:'inherit'})
if(ret.status!==0) process.exit(ret.status??1)
const core=readFileSync(root+'_build/js/release/build/js_api/js_api.js','utf8')
mkdirSync(root+'dist',{recursive:true})
writeFileSync(root+'dist/engine.mjs',core)
const replacement=core.replace(/export\s*\{\s*(\w+)\s+as\s+audit_json\s*\}\s*$/, 'const audit_json = $1;')
if(replacement===core) throw new Error('Unexpected compiler export format')
const sample=JSON.stringify(JSON.parse(readFileSync(root+'examples/sample.json','utf8'))).replace(/</g,'\\u003c')
const template=readFileSync(root+'web/index.template.html','utf8')
writeFileSync(root+'dist/moonstock.html', template.replace('/*COMPILER_OUTPUT*/',()=>replacement).replace('/*SAMPLE_JSON*/',()=>sample))
console.log('Generated dist/engine.mjs and offline dist/moonstock.html')
