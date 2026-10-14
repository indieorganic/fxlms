#!/usr/bin/env python3
"""Regress the measured 200 Hz Q14 dead zone and Q24 fractional updates."""
from pathlib import Path
import subprocess
HERE=Path(__file__).resolve().parent
FPGA=HERE.parents[1]
for q,name in [(14,'engine_kr260'),(24,'engine_q24')]:
    args=['python3',str(HERE/'run_reference.py'),'--generate-only']
    if q==24: args+=['--q24']
    subprocess.run(args,check=True)
    out=FPGA/'sim/results'/name
    subprocess.run(['gcc','-O2','-fwrapv','-I'+str(out),str(HERE/'recorded_vectors.c'),str(out/'anc_core.c'),'-o',str(out/'recorded')],check=True)
    with (out/'recorded_vectors.txt').open('w') as f:
        subprocess.run([str(out/'recorded'),str(HERE/'fixtures/shat_q15.txt'),str(HERE/'fixtures/200hz_q15.txt')],stdout=f,check=True)
    subprocess.run(['verilator','--binary','--timing','-Wno-fatal','-j','2','--top-module','tb_anc_engine_core','--Mdir',str(out/'recorded_obj'),f'+define+ENGINE_Q={q}',f'+define+ENGINE_LEGACY={int(q==14)}','+define+ENGINE_CASES=1',str(FPGA/'tb/tb_anc_engine_core.sv'),str(FPGA/'rtl/anc_engine_core.sv')],stdout=(out/'recorded_compile.log').open('w'),stderr=subprocess.STDOUT,check=True)
    subprocess.run([str(out/'recorded_obj/Vtb_anc_engine_core'),'+vectors='+str(out/'recorded_vectors.txt')],check=True)
