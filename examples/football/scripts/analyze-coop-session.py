"""Audit a football log against its saved production graph, retaining provenance.

Usage: node scripts/py.mjs <this file> <log.gia> <parsed-loop.json> <out-dir>
No fixed generated local-variable indices; graph node APIs identify observations.
"""
import sys, json, hashlib, statistics
from pathlib import Path
from collections import Counter, defaultdict
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / '.agents/skills/debug-log-investigator/scripts'))
import gia_log as g

log, graph_path, out = map(Path, sys.argv[1:4])
out.mkdir(parents=True, exist_ok=True)
report = json.loads(graph_path.read_text(encoding='utf-8-sig'))
nodes = {n['index']: n for n in report['graph']['nodes']}
observations, events, reads = [], [], defaultdict(Counter)
api_counts, seconds, lua_errors = Counter(), Counter(), []
def literal(v):
    if isinstance(v, dict): return literal(v.get('value', v.get('id')))
    return v
def numeric(v):
    if v == '': return 0
    return v

for ri, rec in enumerate(g.load(str(log))):
    fields = list(g.walk_fields(rec, 0, len(rec)))
    sec = next((v for f,w,v,_ in fields if f==3), 0)
    graph = next((next((x for k,_,x,_ in g.walk_fields(v,0,len(v)) if k==2),None) for f,w,v,_ in fields if f==7),None)
    for f,w,v,_ in fields:
        if f in (22,23):
            for k,_,x,_ in g.walk_fields(v,0,len(v)):
                if k==2:
                    msg=x.decode('utf8','replace')
                    events.append({'rec':ri,'sec':sec,'channel':f,'text':msg})
                    if f==23 and ('无法' in msg or 'fail' in msg): lua_errors.append(events[-1])
    payload=next((v for f,w,v,_ in fields if f==21),None)
    if graph!=1082130436 or payload is None: continue
    seconds[sec]+=1
    row={'rec':ri,'sec':sec,'custom':{},'skill_read':{},'skill_write':{},'positions':[], 'teleports':[]}
    frames=g.frames_of(payload)
    row['frames']=len(frames)
    for head,ins,outs,load in frames:
        node=g.read_varint(bytes.fromhex(head),0)[0] if head else 0
        n=nodes.get(node)
        if n is None: raise ValueError(f'unknown node {node} at rec {ri}')
        api=n['api'];api_counts[api]+=1
        iv={(i or 0):numeric(v) for i,t,v in ins};ov={(i or 0):numeric(v) for i,t,v in outs}
        if api in ('获取自定义变量','Get Custom Variable') and 1 in iv:
            key=f"{iv.get(0)}:{iv[1]}"
            value=ov.get(0,'MISSING')
            row['custom'][key]=value
            reads[key][json.dumps(value,ensure_ascii=False)]+=1
        if '技能变量' in api or api in ('Query Skill Variable Value','Set Skill Variable'):
            slot=literal(n['inputs'][0].get('value')) if n['inputs'] else None
            if slot:
                dest='skill_write' if ('设置' in api or api.startswith('Set')) else 'skill_read'
                row[dest][str(slot)]=iv.get(1) if dest=='skill_write' else ov.get(0,'MISSING')
        if api in ('获取实体位置','Get Entity Location'):
            row['positions'].append({'node':node,'entity':iv.get(0),'pos':ov.get(0,'MISSING')})
        if api in ('复杂造物瞬移','Complex Creation Teleport'):
            row['teleports'].append({'node':node,'inputs':iv})
        if iv.get(0)=='B': row['B']={str(k):v for k,v in iv.items()}
    observations.append(row)
    if len(observations)%1000==0: print(f'decoded {len(observations)}',flush=True)

assert observations, 'no kernel detail records'
middle=[seconds[s] for s in range(min(seconds)+1,max(seconds))]
summary={'log':str(log.resolve()),'bytes':log.stat().st_size,'sha256':hashlib.sha256(log.read_bytes()).hexdigest(),
    'graph_provenance':report['input'],'records':len(observations),'seconds':[min(seconds),max(seconds)],
    'complete_seconds':len(middle),'hz_mean':statistics.mean(middle),'hz_histogram':dict(Counter(middle)),
    'low_seconds':{s:seconds[s] for s in range(min(seconds)+1,max(seconds)) if seconds[s]<13},
    'frames_median':statistics.median(r['frames'] for r in observations),'frames_max':max(r['frames'] for r in observations),
    'teleport_records':sum(bool(r['teleports']) for r in observations),
    'custom_reads':{k:dict(v) for k,v in reads.items()},'api_counts':dict(api_counts),
    'lua_errors':lua_errors,'limits':['f3 is integer seconds; no subsecond interval or screen FPS claim','this extractor reports f23 if present; absence does not prove no Lua errors','kernel-only extractor; use the chain audit for other graphs']}
for name,value in [('summary',summary),('trajectory',observations),('events',events)]:
    (out/(name+'.json')).write_text(json.dumps(value,ensure_ascii=False,indent=2 if name!='trajectory' else None)+'\n',encoding='utf8')
print(json.dumps({k:v for k,v in summary.items() if k not in ('custom_reads','api_counts','lua_errors')},ensure_ascii=False,indent=2))
