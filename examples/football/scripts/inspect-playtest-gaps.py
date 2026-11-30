"""Print the complete bounded evidence around every active render gap."""
# @status: active (2026-11-30; read-only diagnostic drilldown)
import json
import sys
from pathlib import Path
root = Path(sys.argv[1])
chains = json.loads((root/'aligned-chain.json').read_text())
rr = json.loads((root/'playtest-records.json').read_text())
ev = json.loads((root/'playtest-events.json').read_text())
vars = json.loads((root/'playtest-variables.json').read_text())
def p(e, k='inputs'): return {(i or 0): v for i, _, v in e[k]}
for c in chains:
    for a,b in zip(c['renders'],c['renders'][1:]):
        if not a['restartsTimer'] or b['time']-a['time']<.22: continue
        print('GAP',json.dumps(dict(session=c['session'],delta=b['time']-a['time'],before=a,after=b)))
        print('RECORDS',json.dumps([{k:v for k,v in r.items() if k not in ('skills','skillWrites')} for r in rr if a['rec']<=r['rec']<=b['rec']]))
        print('ARRIVALS',json.dumps([r for r in c['arrivals'] if a['rec']<=r['rec']<=b['rec']]))
for s in (1,2,3):
    ks=[r for r in rr if r['session']==s and r['graph']==1082130436]
    print('SESSION',s,'SKILLS0',ks[0]['skills'],'WRITES0',ks[0]['skillWrites'])
    print('INPUTS',json.dumps([dict(rec=e['rec'],sec=e['sec'],in_=p(e),out=p(e,'outputs')) for e in ev if e['session']==s and e['graph']==1073741835 and e['api']=='复合:监听信号']))
