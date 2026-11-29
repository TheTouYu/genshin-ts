import json,sys,statistics,math
from pathlib import Path
from collections import Counter,defaultdict
sys.path.insert(0,str(Path.cwd()/'.agents/skills/debug-log-investigator/scripts'))
import gia_log as g
p=Path(__file__).parent
idx=json.loads((p/'index/index.json').read_text()); nodes=json.loads((p/'parsed-listen.json').read_text())['graph']['nodes']; ns={n['index']:n for n in nodes}
err=[]
with (p/'3539.gia').open('rb') as f:
 for meta in idx['records']:
  if meta['graph']!=1073741826 or not meta['f21Bytes']:continue
  f.seek(meta['offset']);r=f.read(meta['bytes'])
  payload=next(v for k,w,v,_ in g.walk_fields(r,0,len(r)) if k==21)
  for fi,(k,w,frame,_) in enumerate(g.walk_fields(payload,0,len(payload))):
   fs=list(g.walk_fields(frame,0,len(frame))); codes=[g.read_varint(v,0)[0] if isinstance(v,bytes) else v for k,w,v,_ in fs if k==7]
   if not codes:continue
   head=next(v for k,w,v,_ in fs if k==1);node=g.read_varint(head,0)[0]
   params={str(k):[g.decode_param(v) for kk,ww,v,_ in fs if kk==k] for k in (4,5)}
   err.append({'rec':meta['rec'],'sec':meta['sec'],'frame':fi,'node':node,'api':ns.get(node,{}).get('api'),'head':head.hex(),'codes':codes,'params':params})
(p/'diagnostic-frames.json').write_text(json.dumps(err,ensure_ascii=False,indent=2))
print('diagnostic',len(err),Counter((x['node'],x['api'],str(x['codes'])) for x in err));print(json.dumps(err[:2],ensure_ascii=False,indent=2))
a=json.loads((p/'chain-actions.json').read_text()); byrec=defaultdict(list)
for x in a:byrec[x['rec']].append(x)
packets=[]
for rec,aa in byrec.items():
 sig=next((x for x in aa if x['graph']==1073741826 and x['api']=='复合:监听信号' and any(v=='B' for _,_,v in x['out'])),None)
 if not sig:continue
 out={i or 0:v for i,t,v in sig['out']}
 clocks=[x for x in aa if x['api']=='Get Current Global Timer Time']
 packets.append({'rec':rec,'sec':sig['sec'],'tick':out[4],'pos':out[5],'vel':out[6],'clock':clocks[0]['out'][0][2] if clocks else None,'wake':any(x['api']=='Start Global Timer' for x in aa),'mirror':any(x['api']=='复合:fb_mirror_ball' for x in aa)})
dd=[{**b,'dt':b['clock']-a['clock'],'tickDelta':b['tick']-a['tick'],'positionDelta':math.dist(b['pos'],a['pos'])} for a,b in zip(packets,packets[1:]) if a['clock'] is not None and b['clock'] is not None]
print('packets',len(packets),'wake',sum(x['wake'] for x in packets),'mirror',sum(x['mirror'] for x in packets),'tickspan',packets[0]['tick'],packets[-1]['tick'])
print('gaps',json.dumps(sorted(dd,key=lambda x:x['dt'],reverse=True)[:8],ensure_ascii=False))
print('dtstats',{'min':min(x['dt'] for x in dd),'median':statistics.median(x['dt'] for x in dd),'max':max(x['dt'] for x in dd),'over.1':sum(x['dt']>.1 for x in dd),'over.45':sum(x['dt']>.45 for x in dd),'under.01':sum(x['dt']<.01 for x in dd)})
(p/'received-packets.json').write_text(json.dumps(packets,ensure_ascii=False))
