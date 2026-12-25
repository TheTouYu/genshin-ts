"""Read the selected source in presentation order. Never write video or user data into Git."""
import argparse
import hashlib
import json
from pathlib import Path

import av
import numpy as np

# Inclusive decoded indices. No conversion from nominal FPS.
SPANS = [(135,153),(1810,1885),(1908,1977),(2520,2585),(3239,3298),
         (7595,7649),(8378,8513),(10043,10224),
         (15389,15501),(15558,15710),(19853,19944),(19986,20102),
         (20166,20256),(20500,20554),(20905,20992),(23745,23780),
         (24293,24315),(24638,24663),(24787,24814),(25301,25324),
         (25451,25471),(25529,25552),(25770,25805)]
WIPE = [(1818,1878),(3344,3401),(3498,3554),(5399,5456),
        (15401,15485),(19862,19933),(20174,20244),(20911,20981)]
TAPS = [143,24302,24647,24797,25311,25458,25540,25781]
STILLS = [0, 1660, 1838, 1910, 2201, 2315, 3530, 3605, 5353,
          7767, 7827, 8037, 8126, 8246, 8785, 9474, 9534, 9628, 9631, 9774, 10289,
          14053, 15283, 15809, 17979, 19441, 19656, 20426, 21094, 23813, 24553,
          25779, 25805, 25906, 26179, 26265]
SOURCE = 'be98b616fc25e251f481b399412071b52a24761b9704d9d441c407320bb2b971'


def bursts(rows, start, end):
    hits = [i for i in range(start, end+1) if rows[i][3] >= .035]
    groups = []
    for i in hits:
        if not groups or i-groups[-1][-1] > 4:
            groups.append([])
        groups[-1].append(i)
    return [[g[0],g[-1],len(g),round(1000*(rows[g[-1]+1][1]-rows[g[0]][1]))] for g in groups]


def measure(path, out):
    with path.open('rb') as src:
        sha = hashlib.file_digest(src, 'sha256').hexdigest()
    if sha != SOURCE:
        raise ValueError('Different cut. Reconfirm frame ranges before using the conclusions.')
    out.mkdir()
    (out/'frames').mkdir()
    wanted = set(STILLS)
    for a,b in SPANS:
        wanted.update(range(a,b+1))
    rows, old = [], None
    with av.open(str(path)) as movie:
        stream = movie.streams.video[0]
        stream.codec_context.thread_count = 6
        stream.codec_context.thread_type = 'AUTO'
        for i,f in enumerate(movie.decode(stream)):
            small = f.reformat(320,135,format='yuv420p',interpolation='AREA')
            lum = np.frombuffer(small.planes[0],dtype=np.uint8).reshape(135,-1)[:,:320].astype('i2')
            diff = np.abs(lum - old) if old is not None else np.zeros_like(lum)
            # Save an exact count and the source timestamp. Apply thresholds before rounding.
            count = int((diff>=12).sum())
            rows.append([i,float(f.pts*f.time_base),int(f.pts),count/diff.size,count])
            old = lum
            if i in wanted:
                img = f.reformat(864,364,format='rgb24',interpolation='AREA').to_image()
                img.save(out/'frames'/f'{i}.jpg',quality=89)
                wanted.remove(i)
    if wanted or len(rows)!=26608 or any(a[1]>b[1] for a,b in zip(rows,rows[1:])):
        raise ValueError('Incomplete or reordered source')
    wipe = []
    for a,b in WIPE:
        groups = bursts(rows,a,b)
        if len(groups)!=2:
            raise ValueError(f'Inspect {a} to {b}, found {groups}')
        delay = round((rows[groups[1][0]][1]-rows[groups[0][0]][1])*1000)
        wipe.append(dict(start=a,end=b,parts=groups,delay=delay))
    summary = dict(sha256=sha,frames=len(rows),spans=SPANS,stills=STILLS,
                   duplicates=sum(a[1]==b[1] for a,b in zip(rows,rows[1:])),
                   cuts=wipe,modal=[dict(frame=k,changes=bursts(rows,k-6,k+6)) for k in TAPS])
    (out/'events.json').write_text(json.dumps(summary,indent=2),encoding='utf8')
    with (out/'time.csv').open('x',encoding='utf8',newline='') as csv:
        csv.write('index,seconds,pts,changed_fraction,count_12_of_43200\n')
        for i,t,pts,r,n in rows:
            csv.write(f'{i},{t:.5f},{pts},{r:.7f},{n}\n')
    print(summary['frames'],summary['duplicates'],len(list((out/'frames').iterdir())))
    print([(c['delay'],c['parts'][1][-1]) for c in wipe],summary['modal'])


if __name__=='__main__':
    cli = argparse.ArgumentParser()
    cli.add_argument('recording',type=Path)
    cli.add_argument('new_directory',type=Path)
    args = cli.parse_args()
    measure(args.recording,args.new_directory)
