// A deliberately small reader for the five fixed review chapters. Raw HTML
// and links outside the packaged chapters are never executed or navigated.
const html=s=>s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;')
export function render(markdown,chapters){
  const inline=s=>html(s)
    .replace(/\x60([^\x60]+)\x60/g,'<code>$1</code>').replace(/\*\*(.+?)\*\*/g,'<strong>$1</strong>')
    .replace(/~~(.+?)~~/g,'<s>$1</s>')
    .replace(/\[([^\]]+)\]\(([^)]+)\)/g,(_,text,path)=>{
      const i=chapters.indexOf(path)
      return i<0?'<span title="'+path+'">'+text+'</span>':'<a href="#review" data-read="'+i+'">'+text+'</a>'
    })
  const rows=markdown.split(/\r?\n/),out=[]
  for(let i=0;i<rows.length;){
    const s=rows[i++]
    if(!s||s.startsWith('> doc-type:')||s.startsWith('> status:')||s.startsWith('> updated:'))continue
    if(s.startsWith('\x60\x60\x60')){
      const block=[]
      while(i<rows.length&&!rows[i].startsWith('\x60\x60\x60'))block.push(rows[i++])
      i++
      out.push('<pre><code>'+html(block.join('\n'))+'</code></pre>')
    }else if(s.startsWith('|')){
      const cells=(row,k)=>'<tr>'+row.slice(1,-1).split('|').map(c=>'<'+k+'>'+inline(c.trim())+'</'+k+'>').join('')+'</tr>'
      out.push('<div class="table"><table><thead>'+cells(s,'th')+'</thead><tbody>')
      if(/^\|[: \-|]+$/.test(rows[i]))i++
      while(rows[i]?.startsWith('|'))out.push(cells(rows[i++],'td'))
      out.push('</tbody></table></div>')
    }else if(s.startsWith('#')){
      const level=Math.min(3,s.match(/^#+/)[0].length)
      out.push('<h'+level+'>'+inline(s.slice(level).trim())+'</h'+level+'>')
    }else if(s.startsWith('> '))out.push('<blockquote><p>'+inline(s.slice(2))+'</p></blockquote>')
    else out.push('<p>'+inline(s.replace(/^- /,'• '))+'</p>')
  }
  return out.join('\n')
}
