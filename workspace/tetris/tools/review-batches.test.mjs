import assert from 'node:assert/strict'
import {test} from 'node:test'
import {l0Table,styleTable} from './review-batches.mjs'
import {mkdtempSync,writeFileSync,mkdirSync,copyFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'

test('L0 needs a full distinct sample, including when the footer says PASS',()=>{
  const good='ok a.lua test run\nok b.lua test run\nL0 PASS  2/2 1.7s\n'
  assert.equal(l0Table(good).passed,2)
  assert.throws(()=>l0Table(good.replace('b.lua','a.lua')))
  assert.throws(()=>l0Table(good.replace('2/2','1/2')))
  assert.throws(()=>l0Table(good.slice(good.indexOf('\n')+1)))
})
test('explicit canvas, edition and complete image inventory',()=>{
  const dir=mkdtempSync(join(tmpdir(),'gsts-replay-index-'))
  mkdirSync(join(dir,'style'))
  const rows=[]
  const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=','base64')
  for(let i=1;i<=8;i++){
    const file='cur-'+i+'.png'
    writeFileSync(join(dir,'style',file),png)
    rows.push('pc-16-9 C:\\example\\'+file+' 1KB 1 image nodes')
  }
  writeFileSync(join(dir,'style.log'),'test tag 1234\n'+rows.join('\n')+'\n全部 textbox 通过框高/宽度判据\n')
  assert.equal(styleTable(dir,'test tag','1234').length,8)
  assert.throws(()=>styleTable(dir,'test tag','1235'))
  copyFileSync(join(dir,'style','cur-1.png'),join(dir,'style','old.png'))
  assert.throws(()=>styleTable(dir,'test tag','1234'))
})
