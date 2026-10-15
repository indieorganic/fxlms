"""Package an isolated objective build; never overwrite the baseline FXE3 bundle."""
from pathlib import Path
import argparse,hashlib,json,shutil
p=argparse.ArgumentParser();p.add_argument('build_root',type=Path);p.add_argument('--objective',type=int,choices=(1,2),required=True);a=p.parse_args()
root=Path(__file__).resolve().parent;build=a.build_root.resolve();obj=a.objective
name=f'kr260_axil_dma_engine3_obj{obj}';dest=root/f'app_axil_dma_engine3_obj{obj}';dest.mkdir(exist_ok=True)
source=build/'kr260_axil_dma/kr260_axil_dma.runs/impl_1/kr260_axil_dma_top.bin'
xsa=build/f'{name}_top.xsa'
assert source.exists() and xsa.exists()
log=(build/'vivado.log').read_text();assert 'BUILD_RECORD_DONE' in log and f'ENGINE_UPDATE_OBJECTIVE={obj}' in log
hashfile=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
shutil.copy2(source,dest/'kr260_axil_dma_top.bit.bin')
for n in ('kr260_axil_dma_top.dtbo','shell.json'):shutil.copy2(root/'app_axil_dma_engine3'/n,dest/n)
shutil.copy2(xsa,root/xsa.name)
assert hashfile(source)==hashfile(dest/'kr260_axil_dma_top.bit.bin')
manifest=dict(image='FXE3',version='0x46584533',app=name,core_objective=obj,abi_note='Same FXE3 register ABI; identify objective by named app and verified bitstream hash, not version register.',files={f.name:hashfile(f) for f in dest.iterdir() if f.is_file() and f.name!='manifest.json'},xsa_sha256=hashfile(xsa),source_sha256={str(f.relative_to(build)):hashfile(f) for f in sorted((build/'rtl').glob('*.sv'))},build_script_sha256=hashfile(root/'build_axil_dma_record.tcl'))
(dest/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n');print(json.dumps(manifest,indent=2))
