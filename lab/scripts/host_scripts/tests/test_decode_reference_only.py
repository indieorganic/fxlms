import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from decode_three_signal import decode

class ReferenceDecodeTest(unittest.TestCase):
    def run_decode(self,reference=True,gain=8388607,image='52454631'):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d);a=np.zeros((20,8),dtype='<u4')
            y=np.where(np.arange(20)%2,100,-100)
            actual=y if reference else (y*gain)>>23
            if gain==0:actual=np.zeros(20,dtype=np.int64)
            a[:,0]=(1<<25);a[1:19,0]|=(1<<24)
            a[:,2]=(actual&0xffffff)|(0xd3<<24);a[:,3]=np.arange(20)
            a[:,4]=1<<24;a[:,5]=1<<24;a[:,6]=y&0xffffff;a[:,7]=np.arange(1,21)
            a.tofile(p/'test_trace.bin')
            m={'capture_layout':'FXD2_THREE_SIGNAL_REPLAY_V1','capture_valid':'1','transport_valid':'1','markers_valid':'1','live_faults':'0','guard_trip':'0','output_gain_q23':str(gain),'completed_frames':'20','requested_frames':'20','ref_gain_q16':'65536','err_gain_q16':'32768','limiter_q23':'65536','image_version':image}
            if reference:m['algorithm']='reference_only_fixed_fir'
            (p/'test_markers.txt').write_text(''.join(k+'='+v+'\n' for k,v in m.items()))
            (p/'test_guard.json').write_text(json.dumps({'tripped':False,'exit_code':0}))
            with contextlib.redirect_stdout(io.StringIO()):return decode(p/'test_trace.bin',p/'test_markers.txt',p/'decoded')
    def test_direct_mapping(self):
        self.assertEqual(self.run_decode()['steady_dac_alignment']['mismatches'],0)
    def test_anc3_direct_mapping(self):
        self.assertEqual(self.run_decode(image='414e4333')['steady_dac_alignment']['mismatches'],0)
    def test_silent(self):
        self.assertEqual(self.run_decode(gain=0)['steady_dac_alignment']['mismatches'],0)
    def test_legacy_gain(self):
        self.assertEqual(self.run_decode(reference=False,image='46584432')['steady_dac_alignment']['mismatches'],0)
    def test_wrong_image(self):
        with self.assertRaises(AssertionError):self.run_decode(image='46584432')
    def test_wrong_enable(self):
        with self.assertRaises(AssertionError):self.run_decode(gain=4194304)
if __name__=='__main__':unittest.main()
