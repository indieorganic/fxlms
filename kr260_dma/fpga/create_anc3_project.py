"""Create the separate ANC3 Vivado project without modifying the baseline project."""
from pathlib import Path
import shutil,sys,xml.etree.ElementTree as ET
P=Path(__file__).resolve().parent;src=P/'kr260_axil_dma';dst=P/'kr260_anc3'
if dst.exists() and '--refresh-project' not in sys.argv:raise SystemExit('Destination exists; open/build the existing ANC3 project instead.')
dst.mkdir(exist_ok=True)
if not (dst/'kr260_anc3.srcs').exists():shutil.copytree(src/'kr260_axil_dma.srcs',dst/'kr260_anc3.srcs',ignore=shutil.ignore_patterns('*.dcp','*.log','*.jou','__pycache__'))
tree=ET.parse(src/'kr260_axil_dma.xpr');root=tree.getroot();root.set('Path',str(dst/'kr260_anc3.xpr'))
for parent in root.iter():
 for child in list(parent):
  if child.tag=='File' and child.get('Path','').endswith('.dcp'):parent.remove(child)
for opt in root.iter('Option'):
 if opt.get('Name')=='TopModule' and opt.get('Val') in ('kr260_axil_dma_top','kr260_axil_top'):opt.set('Val','kr260_anc3_top')
for fs in root.iter('FileSet'):
 for f in list(fs):
  if f.tag=='File' and Path(f.get('Path','')).name in ('aurras_fixed_fir_core.sv','kr260_axil_dma_top.sv','kr260_axil_top.sv'):fs.remove(f)
 if fs.get('Name')=='sources_1':
  for name in ['kr260_anc3_top','anc_trace_record_stream','anc_replay_telemetry','reference_only_fir_core','reference_only_board_core']:
   f=ET.Element('File',Path='$PPRDIR/../rtl/'+name+'.sv');info=ET.SubElement(f,'FileInfo',SFType='SVerilog');ET.SubElement(info,'Attr',Name='UsedIn',Val='synthesis');ET.SubElement(info,'Attr',Name='UsedIn',Val='implementation');ET.SubElement(info,'Attr',Name='UsedIn',Val='simulation');fs.insert(1,f)
tree.write(dst/'kr260_anc3.xpr',encoding='UTF-8',xml_declaration=True)
print(dst/'kr260_anc3.xpr')
