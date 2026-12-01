from pathlib import Path
from collections import defaultdict
from itertools import combinations
import re
files=sorted(Path('lib').rglob('*.dart'))
print('AUDIT_SOURCE_FILES',len(files), 'TOTAL_LINES',sum(len(p.read_text().splitlines()) for p in files))
# Compare token streams, not formatting; retain identifiers and literal values.
# Ignore import/export declarations and comments while preserving line mapping.
rx=re.compile(r'''(?P<comment>//[^\n]*|/\*[\s\S]*?\*/)|(?P<string>r?'(?:\\.|[^'\\])*'|r?"(?:\\.|[^"\\])*")|(?P<word>[A-Za-z_$][\w$]*|\d+(?:\.\d+)?)|(?P<sym>[^\s])''')
sources=[]
for p in files:
    raw=p.read_text()
    rows=raw.splitlines()
    skip=set()
    active=False
    for i,line in enumerate(rows,1):
        if re.match(r'^\s*(import|export|part of|part)\s',line):active=True
        if active:
            skip.add(i)
            if ';' in line:active=False
    tokens=[]; lines=[]; pos=0; line=1
    for m in rx.finditer(raw):
        line+=raw.count('\n',pos,m.start()); pos=m.start()
        if m.lastgroup=='comment' or line in skip:continue
        tokens.append(m.group());lines.append(line)
    sources.append((str(p),tokens,lines,rows))
# Winnowing: index 36-token anchors at six-token steps, with every-position
# lookups, extend matching anchors, and retain maximal pairs.
N=48
index=defaultdict(list)
for f,(_,ts,_,_) in enumerate(sources):
    for i in range(0,len(ts)-N+1,6):
        key=tuple(ts[i:i+N])
        if len(set(key))<13:continue
        index[key].append((f,i))
matches={}
for g,(p,ts,ls,rows) in enumerate(sources):
    for j in range(len(ts)-N+1):
        key=tuple(ts[j:j+N])
        refs=index.get(key,())
        if len(refs)>24:continue
        for f,i in refs:
            if f>g or (f==g and i>=j):continue
            at=sources[f][1]
            x=i;y=j
            while x>0 and y>0 and at[x-1]==ts[y-1] and (f!=g or x-1<y-1):
                x-=1;y-=1
            n=N+i-x
            while x+n<len(at) and y+n<len(ts) and at[x+n]==ts[y+n] and (f!=g or x+n<y):
                n+=1
            if n<60:continue
            if len(set(at[x:x+n]))<18:continue
            a,b=sources[f][2],ls
            if a[x+n-1]-a[x]<5 or b[y+n-1]-b[y]<5:continue
            matches[(f,x,g,y)]=n
print('AUDIT_CLONE_PAIRS',len(matches))
def platform(p):return any(k in p for k in ('_web.dart','web_','_native.dart','app.dart','home_page.dart','settings_page.dart','account_store.dart','sync_coordinator.dart'))
ordered=sorted(matches.items(),key=lambda t:(not (platform(sources[t[0][0]][0]) and platform(sources[t[0][2]][0])),-t[1]))
for (f,x,g,y),n in ordered[:180]:
    a,_,al,ar=sources[f];b,_,bl,br=sources[g]
    # show enough context to triage actual duplication vs adapter plumbing
    preview=' '.join(z.strip() for z in ar[al[x]-1:min(al[x]+3,al[x+n-1])])
    print(f'CLONE {n} tokens {a}:{al[x]}-{al[x+n-1]} | {b}:{bl[y]}-{bl[y+n-1]} | {preview[:220]}')
print('AUDIT_END')
