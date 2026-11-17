"""Validate FXD2/REF1/ANC3 32-byte frames and export controller transactions.

No guessed offset or correlation alignment is used for the replay stream.
The independent core sequence identifies repeated held snapshots and missing data.
"""
import argparse,json
from pathlib import Path
import numpy as np

def decode(trace,markers,out):
    m=dict(line.split('=',1) for line in markers.read_text().splitlines())
    assert m['capture_layout']=='FXD2_THREE_SIGNAL_REPLAY_V1','wrong capture ABI'
    assert all(m[k]=='1' for k in ('capture_valid','transport_valid','markers_valid')),'invalid capture'
    assert m['live_faults']=='0' and m['guard_trip']=='0','hardware fault'
    gain=int(m['output_gain_q23'])
    reference_only=m.get('algorithm')=='reference_only_fixed_fir'
    if reference_only:
        assert m['image_version'].lower() in ('52454631','414e4333'),'reference-only data requires REF1 or ANC3'
        assert gain in (0,8388607),'REF1 output word is an enable, not an extra gain'
    if gain!=0:
        guard=trace.with_name(trace.name.removesuffix('_trace.bin')+'_guard.json')
        assert guard.exists(),'nonzero-output capture requires external guard report'
        g=json.loads(guard.read_text());assert g['tripped'] is False and g['exit_code']==0,'external guard rejected capture'
    assert trace.stat().st_size%32==0,'partial frame'
    a=np.fromfile(trace,dtype='<u4').reshape(-1,8);assert len(a)==int(m['completed_frames'])==int(m['requested_frames'])
    assert np.all(a[:,2]>>24==0xd3),'bad format tag'
    assert np.all((a[:,0]>>26)==0),'overflow/reserved flags'
    assert np.all(a[:,1]>>24==0),'reserved error flags'
    assert np.all(np.diff(a[:,3]).astype(np.uint32)==1),'frame discontinuity'
    valid=(a[:,0]>>25)&1;seq=a[:,7]
    assert np.all(valid==(seq!=0)),'transaction validity'
    assert np.all((a[valid!=0,4]>>24)==1),'transaction flags'
    changes=np.flatnonzero(np.r_[True,seq[1:]!=seq[:-1]] & (valid!=0))
    assert len(changes)>0 and np.array_equal(seq[changes],np.arange(1,len(changes)+1)),'missing core transaction'
    # Held transaction snapshots must remain bit-identical until their sequence changes.
    same=(seq[1:]==seq[:-1]);assert np.all(a[1:,4:][same]==a[:-1,4:][same]),'incoherent held snapshot'
    def signed(w):
        v=(w&0xffffff).astype(np.int64);return np.where(v>=0x800000,v-0x1000000,v)
    x=signed(a[changes,4]);e=signed(a[changes,5]);y=signed(a[changes,6]);lat=(a[changes,5]>>24)|((a[changes,6]>>24)<<8)
    assert np.all(lat>0) and np.all(lat<65535),'latency overflow'
    out.mkdir(parents=True,exist_ok=True)
    tx=out/'transactions.txt';np.savetxt(tx,np.column_stack([seq[changes],x,e,y,lat]),fmt='%d')
    np.savetxt(out/'transaction_frames.txt',np.column_stack([seq[changes],a[changes,3]]),fmt='%d')
    # Diagnostic association to scaled raw mic pairs; replay itself uses exact core words.
    rawx=signed(a[:,0]);rawe=signed(a[:,1]);gx=int(m['ref_gain_q16']);ge=int(m['err_gain_q16'])
    sx=np.clip((rawx*gx)>>16,-8388608,8388607);se=np.clip((rawe*ge)>>16,-8388608,8388607)
    offsets={}
    for delta in range(-3,2):
        idx=changes+delta;ok=(idx>=0)&(idx<len(a));idx=idx[ok]
        offsets[str(delta)]=int(np.count_nonzero((sx[idx]==x[ok])&(se[idx]==e[ok])))
    r={'frames':len(a),'transactions':len(changes),'first_frame':int(a[0,3]),'last_frame':int(a[-1,3]),'latency_cycles_min':int(lat.min()),'latency_cycles_max':int(lat.max()),'raw_pair_match_count_by_frame_offset':offsets,'nonzero_core_outputs':int(np.count_nonzero(y)),'max_abs_dac_q23':int(abs(signed(a[:,2])).max())}
    on=np.flatnonzero((a[:,0]>>24)&1)
    if int(m.get('ramp_step','0'))==0 and len(on)>8:
        selected=on[4:-4]
        if reference_only:
            predicted=signed(a[:,6]) if gain else np.zeros(len(a),dtype=np.int64)
        else:
            predicted=np.clip(np.clip((signed(a[:,6])*gain)>>23,-8388608,8388607),-int(m['limiter_q23']),int(m['limiter_q23']))
        error=predicted[selected]-signed(a[selected,2])
        r['steady_dac_alignment']={'frames':len(selected),'mismatches':int(np.count_nonzero(error)),'maximum_error_q23':int(abs(error).max()),'excludes_anc_edge_frames':4,'scope':'fixed gain/limiter only; not transient mute/ramp verification'}
        if reference_only:r['steady_dac_alignment']['scope']='REF1 direct DAC-domain output; ramp/limiter already inside core; edge mute excluded'
    (out/'decode.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2));return r
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('trace',type=Path);p.add_argument('markers',type=Path);p.add_argument('output',type=Path);a=p.parse_args();decode(a.trace,a.markers,a.output)
