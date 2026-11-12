"""Independent Python integer oracle for directed/random RTL tests."""
from pathlib import Path
import argparse,json,random
import numpy as np
from scipy.io import wavfile

def rounded(v,shift):
    sign=-1 if v<0 else 1
    q,r=divmod(abs(v),1<<shift)
    if r>(1<<(shift-1)) or (r==(1<<(shift-1)) and q&1):q+=1
    return sign*q

def oracle(coef,frac,step,limit,guard,xs):
    hist=[0]*len(coef);ramp=0;result=[]
    for x in xs:
        if x in (8388607,-8388608):result.append((x,0,0,1));break
        hist=[x]+hist[:-1];ramp=min(65536,ramp+step)
        v=rounded(sum(a*b for a,b in zip(hist,coef))*ramp,frac+16)
        fault=2 if abs(v)>=guard else 0
        result.append((x,0 if fault else max(-limit,min(limit,v)),int(not fault and abs(v)>limit),fault))
        if fault:break
    return result

def main():
    ap=argparse.ArgumentParser();ap.add_argument('out',type=Path);ap.add_argument('--unit-only',action='store_true');a=ap.parse_args();p=a.out;p.mkdir(parents=True,exist_ok=True)
    rng=random.Random(20261112);cases=[];L=7
    def add(c,f,s,lim,g,x):cases.append((c,f,s,lim,g,oracle(c,f,s,lim,g,x)))
    add([1]+[0]*6,1,65536,100,200,[1,3,-1,-3,5,-5,7,-7,2,-2,0]*4)
    add([1]+[0]*6,0,1,8388606,8388607,[200000]*80)
    add([4194304,-2097152,1000000,-3000000,8388607,-8388608,400000],23,12345,200000,8388607,[rng.randrange(-500000,500001) for _ in range(160)])
    add([8388607]*L,0,65536,65536,58982,[8388606]) # accumulator-scale overflow cannot wrap past guard
    add([-8388608]*L,0,65536,65536,58982,[8388606])
    add([1]+[0]*6,0,65536,100,200,[99,100,101,-101,199,200])
    add([1]+[0]*6,0,65536,100,200,[-99,-100,-101,-199,-200])
    for rail in (8388607,-8388608):add([1]+[0]*6,0,65536,65536,58982,[3,4,rail])
    for f in range(31):
        for _ in range(3):
            c=[rng.randrange(-8388608,8388608) for k in range(L)]
            add(c,f,rng.choice([1,64,12345,65536]),rng.choice([1000,65536,8388606]),8388607,[rng.randrange(-10000,10001) for k in range(100)])
    with (p/'unit_vectors.txt').open('w') as out:
        for c,f,s,lim,g,rows in cases:
            out.write(f'{L} {f} {s} {lim} {g} {len(rows)}\n')
            out.write('\n'.join(map(str,c))+'\n')
            out.writelines(' '.join(map(str,r))+'\n' for r in rows)
    (p/'unit_vectors.json').write_text(json.dumps({'seed':20261112,'cases':len(cases),'samples':sum(len(c[-1]) for c in cases),'oracle':'Python unbounded integers, one ties-even rounding'},indent=2)+'\n')
    if not a.unit_only:
        source=Path(__file__).resolve().parents[3]/'lab/results/2026-11-12_moved_reference_noise/validation_off_right.wav'
        fs,y=wavfile.read(source);assert fs==24000
        np.savetxt(p/'analysis_error.txt',(y[4*fs:28*fs].astype(np.int64)>>8),fmt='%d')
        words=(p/'coefficients.hex').read_text().split()
        assert len(words)<=1050
        (p/'max_taps.hex').write_text('\n'.join(words+['000000']*(1050-len(words)))+'\n')
        (p/'one_tap.hex').write_text('000001\n')
        one=oracle([1],0,64,65536,58982,[rng.randrange(-1000,1001) for _ in range(4096)])
        (p/'one_tap_replay.txt').write_text(''.join(f'{x} {y}\n' for x,y,_,_ in one))
    print('UNIT_VECTORS',len(cases),sum(len(c[-1]) for c in cases))
if __name__=='__main__':main()
