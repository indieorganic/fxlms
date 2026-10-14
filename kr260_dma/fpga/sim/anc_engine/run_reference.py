#!/usr/bin/env python3
"""Build independent upstream C vectors; compare outputs, telemetry and weights."""
import argparse
from pathlib import Path
import subprocess

REPO = Path(__file__).resolve().parents[4]
FPGA = REPO / 'kr260_dma/fpga'
p = argparse.ArgumentParser()
p.add_argument('--objective',type=int,choices=(0,1,2),default=0)
p.add_argument('--q24', action='store_true')
p.add_argument('--small', action='store_true')
p.add_argument('--generate-only', action='store_true')
a = p.parse_args()
if a.objective and not a.q24:p.error('objective experiments require Q24')
if a.small and a.q24: p.error("--q24 uses the full KR260 filter configuration")
taps, shat, fs = (32, 16, 16000) if a.small else (1024, 750, 24000)
out = FPGA / 'sim/results' / ('engine_q24' if a.q24 else 'engine_small' if a.small else 'engine_kr260')
if a.objective:out=out.with_name(out.name+f'_objective{a.objective}')
out.mkdir(parents=True, exist_ok=True)
up = REPO / 'third_party/anc-engine'
h = (up / 'anc_core.h').read_text()
for key, old, new in [('ANC_NUM_TAPS', '32u', f'{taps}u'), ('ANC_SHAT_TAPS', '16u', f'{shat}u'), ('ANC_FS_HZ', '16000u', f'{fs}u')]:
    import re
    h = re.sub(r'(#define\s+' + key + r'\s+)' + old, lambda m: m[1]+new, h)
if not a.small:
    h = re.sub(r'(#define\s+ANC_GRAD_SHIFT\s+)29', lambda m: m[1]+'34', h)
if a.q24:
    h=re.sub(r'(#define\s+ANC_WEIGHT_Q\s+)14',lambda m:m[1]+'24',h)
    h=re.sub(r'(#define\s+ANC_GRAD_SHIFT\s+)34',lambda m:m[1]+'24',h)
(out / 'anc_core.h').write_text(h)
c = (up / 'anc_core.c').read_text()
# Full-scale long measured FIRs can overflow upstream's signed int32 accumulator.
# Widen the configured oracle and RTL together; default-size oracle remains exact.
c = c.replace('int32_t  acc32;', 'int64_t  acc32;')
if a.q24: c=c.replace('int armed = (x_pow > ANC_WD_X_FLOOR);','int armed = 0;')
if a.objective:
    c=c.replace('static int16_t  fx_prev;', 'static int32_t dc_fx,dc_err,lp_fx,lp_err;\nstatic int16_t  fx_prev;')
    c=c.replace('fx_prev      = 0;', 'dc_fx=dc_err=lp_fx=lp_err=0; fx_prev      = 0;')
    c=c.replace('fxd = sat16c((int32_t)fx_new - (int32_t)fx_prev, &sat_aux);',
       'int32_t hp=(int32_t)fx_new-dc_fx; dc_fx+=hp>>8; lp_fx+=(hp-lp_fx)>>2; fxd=sat16c('+('lp_fx' if a.objective==1 else 'hp')+', &sat_aux);')
    c=c.replace('int16_t ed = sat16c((int32_t)err_in - (int32_t)err_prev, &sat_aux);',
       'int32_t hp=(int32_t)err_in-dc_err; dc_err+=hp>>8; lp_err+=(hp-lp_err)>>2; int16_t ed=sat16c('+('lp_err' if a.objective==1 else 'hp')+', &sat_aux);')
(out / 'anc_core.c').write_text(c)
subprocess.run(['gcc', '-O2', '-Wall', '-Wextra', '-fwrapv', '-I'+str(out),
                ('-DENGINE_Q24' if a.q24 else '-DENGINE_Q14'), str(Path(__file__).with_name('reference_vectors.c')), str(out/'anc_core.c'),
                '-lm', '-o', str(out/'oracle')], check=True)
with (out/'vectors.txt').open('w') as f:
    subprocess.run([str(out/'oracle')], stdout=f, check=True)
if not a.generate_only:
    subprocess.run(['verilator', '--binary', '--timing', '-Wno-fatal', '-j', '2',
        '--top-module', 'tb_anc_engine_core', '--Mdir', str(out/'obj'),
        f'+define+ENGINE_OBJECTIVE={a.objective}', f'+define+ENGINE_Q={24 if a.q24 else 14}', f'+define+ENGINE_LEGACY={0 if a.q24 else 1}', f'+define+ENGINE_TAPS={taps}', f'+define+ENGINE_SHAT={shat}', f'+define+ENGINE_FS={fs}',
        str(FPGA/'tb/tb_anc_engine_core.sv'), str(FPGA/'rtl/anc_engine_core.sv')], check=True,
        stdout=(out/'compile.log').open('w'), stderr=subprocess.STDOUT)
    subprocess.run([str(out/'obj/Vtb_anc_engine_core'), '+vectors='+str(out/'vectors.txt')], check=True)
