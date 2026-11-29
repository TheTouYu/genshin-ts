"""Read-only whole-log chain audit; preserve raw values and unknown diagnostic fields.

node scripts/py.mjs examples/football/scripts/audit-log-chain.py <evidence-dir>
"""
# @status: active (2026-11-30; offline diagnostic evidence)
import sys, json, statistics
from pathlib import Path
from collections import Counter, defaultdict
sys.path.insert(0, str(Path(__file__).resolve().parents[3] / '.agents/skills/debug-log-investigator/scripts'))
import gia_log as g

root=Path(sys.argv[1]); idx=json.loads((root/'index/index.json').read_text())
graphs={}
for name in ('loop','listen','render'):
    report=json.loads((root/('parsed-'+name+'.json')).read_text(encoding='utf-8-sig'))
    graphs[report['graph']['id']]={n['index']:n for n in report['graph']['nodes']}
rows=[]; actions=[]; anomalies=[]; counts=Counter(); fields=Counter(); extras=Counter(); samples=Counter()
def raw(v):
    if not isinstance(v,bytes):return v
    return {'hex':v.hex(),'text':g.printable(v)}
with Path(idx['source']['path']).open('rb') as stream:
    for meta in idx['records']:
        stream.seek(meta['offset']); rec=stream.read(meta['bytes'])
        fs=list(g.walk_fields(rec,0,len(rec)))
        for f,w,v,_ in fs:
            fields[str(f)]+=1
            if f not in (1,2,3,4,5,6,7,8,9,10,21,22,23):
                anomalies.append({'rec':meta['rec'],'sec':meta['sec'],'recordField':f,'value':raw(v)})
        payload=next((v for f,w,v,_ in fs if f==21),None)
        if payload is None:continue
        frames=g.frames_of(payload); load=0; loads=0; apis=Counter()
        for fi,(head,ins,outs,cost) in enumerate(frames):
            node=g.read_varint(bytes.fromhex(head),0)[0] if head else 0
            n=graphs.get(meta['graph'],{}).get(node,{})
            api=n.get('api','UNKNOWN'); apis[api]+=1; counts[(str(meta['graph']),api)]+=1
            if cost is not None:load+=cost; loads+=1
            keep=any(s in api for s in ('信号','位置','瞬移','变量','Motion','Timer','Location','Variable','Signal','Player','Character','List','列表','玩家','角色'))
            # Client locals are large; kernel trajectory is collected separately.
            if keep and (meta['graph']!=1082130436 or any(s in api for s in ('信号','瞬移','位置'))):
                actions.append({'rec':meta['rec'],'sec':meta['sec'],'graph':meta['graph'],'frame':fi,'node':node,'api':api,'head':head,'in':ins,'out':outs,'load':cost})
        rows.append({'rec':meta['rec'],'sec':meta['sec'],'graph':meta['graph'],'entity':meta['fields'].get('9'),'frames':len(frames),'load':load,'loadFrames':loads,'apis':dict(apis)})
        # f7 diagnostics are retained in full; other unknown fields get bounded samples.
        for fi,(f,w,frame,_) in enumerate(g.walk_fields(payload,0,len(payload))):
            if w!=2:continue
            for ff,ww,v,_ in g.walk_fields(frame,0,len(frame)):
                if ff not in (1,4,5,6):
                    extras[str(ff)]+=1
                    value=raw(v)
                    if ff==7 or samples[str(ff)]<5:
                        head=next((v for k,w,v,_ in g.walk_fields(frame,0,len(frame)) if k==1),b'')
                        node=g.read_varint(head,0)[0] if head else 0
                        n=graphs.get(meta['graph'],{}).get(node,{})
                        params=[g.decode_param(v) for k,w,v,_ in g.walk_fields(frame,0,len(frame)) if k==4]
                        anomalies.append({'rec':meta['rec'],'sec':meta['sec'],'graph':meta['graph'],'frame':fi,'node':node,'api':n.get('api'),'frameField':ff,'value':value,'in':params})
                        samples[str(ff)]+=1
        if len(rows)%500==0:print('decoded',len(rows),flush=True)
summary={'source':idx['source'],'countSemantics':'API buckets group frames by the first head varint; nested frames are not composite invocation counts','recordFields':dict(fields),'extraFrameFields':dict(extras),'anomalies':len(anomalies),'graphs':{}}
for gid in sorted(set(r['graph'] for r in rows)):
    rr=[r for r in rows if r['graph']==gid]; sec=Counter(r['sec'] for r in rr)
    lo,hi=min(sec),max(sec); mid=[sec[s] for s in range(lo+1,hi)]
    summary['graphs'][str(gid)]={'records':len(rr),'seconds':[lo,hi],'hzMeanInterior':statistics.mean(mid) if mid else None,'hzHistogram':dict(Counter(mid)),'secondsUnder13':{str(s):sec[s] for s in range(lo+1,hi) if sec[s]<13},'frameMedian':statistics.median(r['frames'] for r in rr),'frameMax':max(r['frames'] for r in rr),'loadTotal':sum(r['load'] for r in rr),'loadFrames':sum(r['loadFrames'] for r in rr),'apiCounts':{api:n for (graph,api),n in counts.items() if graph==str(gid)}}
for name,data in [('chain-summary',summary),('chain-records',rows),('chain-actions',actions),('chain-anomalies',anomalies)]:
    (root/(name+'.json')).write_text(json.dumps(data,ensure_ascii=False,indent=2 if name=='chain-summary' else None)+'\n',encoding='utf8')
print(json.dumps({k:v for k,v in summary.items() if k!='graphs'},ensure_ascii=False,indent=2))
