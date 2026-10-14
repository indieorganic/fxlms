"""Plot all three captures; positive reduction means quieter, no transport inference."""
import json
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
HERE = Path(__file__).resolve().parent
report = json.loads((HERE/'acoustic_ab.json').read_text())
fig, axes = plt.subplots(3, 2, figsize=(12, 10), constrained_layout=True)
results = []
def rms(x):
    return float(np.sqrt(np.mean((x-x.mean())**2)))
for row, run in enumerate(report['runs']):
    name = run['name']
    fs, x = wavfile.read(HERE/(name+'_left.wav'))
    fs2, e = wavfile.read(HERE/(name+'_right.wav'))
    assert fs==fs2==24000
    x=x.astype(float)/2147483648; e=e.astype(float)/2147483648
    m=run['markers']; first=int(m['anc_first_frame']); last=int(m['anc_last_frame'])
    off=slice(fs, first-fs//4); early=slice(first+fs//2, first+3*fs)
    on=slice(last-4*fs, last-fs//2)
    ref_ratio=rms(x[on])/rms(x[off])
    reduction=20*np.log10(rms(e[off])/rms(e[on]))
    f, poff=welch(e[off],fs,nperseg=4096)
    _, pon=welch(e[on],fs,nperseg=4096)
    band=(f>=180)&(f<=1000)
    result={'core':name,'error_ac_rms_reduction_db':float(reduction),
            'early_reduction_db':float(20*np.log10(rms(e[off])/rms(e[early]))),
            'reference_change_db':float(20*np.log10(ref_ratio)),
            'error_reference_normalized_reduction_db':float(reduction+20*np.log10(ref_ratio)),
            'band_180_1000_reduction_db':float(10*np.log10(poff[band].sum()/pon[band].sum())),
            'raw_error_clipped_samples':int(np.count_nonzero(abs(e)>=0.9999)),
            'late_error_dominant_hz':float(f[np.argmax(pon)]),
            'anc_error_clipped_fraction':float(np.mean(abs(e[first:last+1])>=0.9999)),
            'output_gain_q23':run['output_gain_q23'],
            'telemetry':{k:int(v) for k,v in m.items() if k.startswith('engine_')}}
    results.append(result)
    windows=np.arange(0,len(e)-2400,2400)
    axes[row,0].plot(windows/fs,[20*np.log10(max(rms(e[k:k+2400]),1e-12)) for k in windows])
    axes[row,0].axvspan(first/fs,last/fs,alpha=.15,color='green',label='ANC selected')
    title=f'{name}: {reduction:+.2f} dB error reduction'
    if result['raw_error_clipped_samples']:
        title=f'{name}: FAILED, {-reduction:.2f} dB increase (ADC clipped)'
    axes[row,0].set(title=title,xlabel='Time (s)',ylabel='Error AC RMS (dBFS)')
    axes[row,0].legend()
    axes[row,1].plot(f,10*np.log10(poff+1e-20),label='Before')
    axes[row,1].plot(f,10*np.log10(pon+1e-20),label='Late ANC')
    axes[row,1].set(xlim=(100,12000),xscale='log',xlabel='Frequency (Hz)',ylabel='PSD (dBFS/Hz)'); axes[row,1].legend()
fig.savefig(HERE/'comparison.png',dpi=150)
out={'runs':results,'note':'Sequential exploratory trials, different output gains/polarities as listed. Same source file and mic gains; no repeated-trial confidence interval. Aurras uses the simple fixed-delay filter. The initial engine trial clipped the error ADC and is a failed acoustic test, not a valid attenuation benchmark.'}
(HERE/'comparison.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps(out,indent=2))
