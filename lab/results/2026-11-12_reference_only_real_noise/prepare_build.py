"""Prepare an isolated build from repository sources, never overwrite a project.
Usage: python3 prepare_build.py /tmp/new_trace3_build
Then invoke Vivado with build_trace3.tcl -tclargs /tmp/new_trace3_build 0.
"""
import argparse,shutil,json,hashlib
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('destination',type=Path);a=p.parse_args()
HERE=Path(__file__).resolve().parent;REPO=HERE.parents[2];source=REPO/'kr260_dma/fpga';root=a.destination.resolve()
root.mkdir(parents=True,exist_ok=False)
ignore=shutil.ignore_patterns('*.runs','*.cache','*.hw','*.sim','.Xil','*.jou','*.log')
for name in ('rtl','ip_repo','kr260_axil_dma'):
 shutil.copytree(source/name,root/name,ignore=ignore)
shutil.copy2(source/'kr260_axil_dma.xdc',root/'kr260_axil_dma.xdc')
shutil.copy2(HERE/'kr260_axil_dma_top.sv',root/'rtl/kr260_axil_dma_top.sv')
manifest={'root':str(root),'version':'REF1','rtl_sha256':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in (root/'rtl').glob('*.sv')}}
(root/'source_manifest.json').write_text(json.dumps(manifest,indent=2)+'\n');print(root)
