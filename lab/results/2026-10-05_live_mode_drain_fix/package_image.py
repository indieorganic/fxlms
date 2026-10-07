import hashlib,json,shutil,sys
from pathlib import Path
repo=Path(__file__).resolve().parents[3];out=Path(__file__).resolve().parent
build=Path(sys.argv[1]).resolve()
report=build/'record_timing_summary.rpt'
text=report.read_text();assert 'All user specified timing constraints are met.' in text
rows=text.splitlines();header=next(i for i,line in enumerate(rows) if 'WNS(ns)' in line)
values=rows[header+2].split();setup=float(values[0]);hold=float(values[4]);assert setup>=0 and hold>=0
assert (repo/'kr260_dma/fpga/rtl/fxlms_core_arbiter.sv').read_bytes()==(build/'rtl/fxlms_core_arbiter.sv').read_bytes()
bundle=repo/'kr260_dma/fpga/app_axil_dma_drain';bundle.mkdir(exist_ok=True)
shutil.copy(build/'kr260_axil_dma/kr260_axil_dma.runs/impl_1/kr260_axil_dma_top.bin',bundle/'kr260_axil_dma_top.bit.bin')
for name in ['kr260_axil_dma_top.dtbo','shell.json']:
 shutil.copy(repo/'kr260_dma/fpga/app_axil_dma_rec2'/name,bundle/name)
xsa=repo/'kr260_dma/fpga/kr260_axil_dma_drain_top.xsa';shutil.copy(build/'kr260_axil_dma_top.xsa',xsa)
shutil.copy(report,out/'timing_summary.rpt')
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
m={'bitstream':str((bundle/'kr260_axil_dma_top.bit.bin').relative_to(repo)),'bitstream_sha256':sha(bundle/'kr260_axil_dma_top.bit.bin'),'xsa':str(xsa.relative_to(repo)),'xsa_sha256':sha(xsa),'setup_slack_ns':setup,'hold_slack_ns':hold,'record_interface':'REC2 unchanged','arbiter_sha256':sha(repo/'kr260_dma/fpga/rtl/fxlms_core_arbiter.sv'),'change':'Hold transaction mode until core idle; no timeout relaxation'}
(out/'build_manifest.json').write_text(json.dumps(m,indent=2)+'\n');print(json.dumps(m,indent=2))
