"""Package a completed FXE3 implementation without replacing prior bundles."""
from pathlib import Path
import hashlib,json,shutil
root=Path(__file__).resolve().parent
p=root/'app_axil_dma_engine3';p.mkdir(exist_ok=True)
source=root/'kr260_axil_dma/kr260_axil_dma.runs/impl_1/kr260_axil_dma_top.bin'
shutil.copyfile(source,p/'kr260_axil_dma_top.bit.bin')
for name in ('kr260_axil_dma_top.dtbo','shell.json'):shutil.copyfile(root/'app_axil_dma_engine2'/name,p/name)
hashfile=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
assert hashfile(source)==hashfile(p/'kr260_axil_dma_top.bit.bin')
files=[*sorted((root/'rtl').glob('*.sv')),root.parent/'sw/kr260_anc_tool.c',root/'build_axil_dma_record.tcl']
manifest=dict(image='FXE3',version='0x46584533',core_objective=0,
 files={f.name:hashfile(f) for f in p.iterdir() if f.is_file() and f.name!='manifest.json'},
 xsa_sha256=hashfile(root/'kr260_axil_dma_engine3_top.xsa'),
 source_sha256={str(f.relative_to(root.parents[1])):hashfile(f) for f in files})
(p/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(manifest['files']['kr260_axil_dma_top.bit.bin'])
