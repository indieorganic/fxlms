"""Package a completed, timing-checked ANC3 build without deploying it."""
from pathlib import Path
import hashlib
import json
import shutil

root = Path(__file__).resolve().parent
project = root / 'kr260_anc3'
evidence = root.parents[1] / 'lab/results/2026-11-17_anc3_project'
log = (evidence / 'build_console.log').read_text()
if 'BUILD_ANC3_DONE' not in log.splitlines():
    raise SystemExit('Build has not completed its structural and timing checks.')
image = project / 'kr260_anc3.runs/impl_1/kr260_anc3_top.bin'
xsa = root / 'kr260_anc3_top.xsa'
assert image.is_file() and xsa.is_file()
bundle = root / 'app_anc3'
bundle.mkdir(exist_ok=True)
# Preserve the filename referenced by the unchanged device-tree overlay.
shutil.copy2(image, bundle / 'kr260_axil_dma_top.bit.bin')
for name in ('kr260_axil_dma_top.dtbo', 'shell.json'):
    shutil.copy2(root / 'app_axil_dma_engine3' / name, bundle / name)
(bundle / '.gitignore').write_text('!kr260_axil_dma_top.bit.bin\n')
for name in ('core_inventory.txt', 'timing_summary.rpt',
             'synthesis_utilization.rpt', 'implementation_utilization.rpt'):
    shutil.copy2(project / name, evidence / name)
files = [bundle / 'kr260_axil_dma_top.bit.bin', bundle / 'kr260_axil_dma_top.dtbo',
         xsa, root / 'rtl/kr260_anc3_top.sv', root.parent / 'sw/kr260_anc3_tool.c']
manifest = {
    'app': 'kr260_anc3', 'version': '0x414e4333',
    'project': 'kr260_anc3/kr260_anc3.xpr', 'top': 'kr260_anc3_top',
    'modes': {'2': 'fxlms', '6': 'anc_engine', '7': 'reference_only'},
    'reserved_muted_modes': [5], 'engine_update_objective': 0,
    'core_inventory': (project / 'core_inventory.txt').read_text().strip(),
    'checks': ['synthesis core inventory', 'setup timing', 'hold timing'],
    'board_image_deployed': False, 'acoustic_validation': 'not performed',
    'sha256': {str(p.relative_to(root.parent.parent)): hashlib.sha256(p.read_bytes()).hexdigest()
               for p in files},
}
(bundle / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
print(json.dumps(manifest, indent=2))
