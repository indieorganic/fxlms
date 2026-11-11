"""Reject malformed diagnostic records before replay can claim a match."""
import tempfile,unittest,contextlib,io
from pathlib import Path
import numpy as np
from decode_three_signal import decode
class DecodeTest(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.p=Path(self.tmp.name)
  self.a=np.zeros((4,8),dtype='<u4');self.a[:,0]=3<<24;self.a[:,2]=0xd3<<24;self.a[:,3]=np.arange(4)
  self.a[:,4]=1<<24;self.a[:,5]=5<<24;self.a[:,7]=[1,1,2,2]
  self.m='capture_layout=FXD2_THREE_SIGNAL_REPLAY_V1\ncapture_valid=1\ntransport_valid=1\nmarkers_valid=1\nlive_faults=0\nguard_trip=0\ncompleted_frames=4\nrequested_frames=4\noutput_gain_q23=0\nlimiter_q23=65536\nref_gain_q16=32768\nerr_gain_q16=32768\n'
 def tearDown(self):self.tmp.cleanup()
 def run_decode(self):
  self.a.tofile(self.p/'t.bin');(self.p/'m.txt').write_text(self.m)
  with contextlib.redirect_stdout(io.StringIO()):return decode(self.p/'t.bin',self.p/'m.txt',self.p/'out')
 def test_good(self):self.assertEqual(self.run_decode()['transactions'],2)
 def test_frame_gap(self):
  self.a[2,3]=8
  with self.assertRaises(AssertionError):self.run_decode()
 def test_sequence_gap(self):
  self.a[2:,7]=3
  with self.assertRaises(AssertionError):self.run_decode()
 def test_held_corruption(self):
  self.a[1,4]+=1
  with self.assertRaises(AssertionError):self.run_decode()
 def test_bad_tag(self):
  self.a[0,2]=0
  with self.assertRaises(AssertionError):self.run_decode()
 def test_overflow(self):
  self.a[2,0]|=1<<26
  with self.assertRaises(AssertionError):self.run_decode()
 def test_invalid_markers(self):
  self.m=self.m.replace('markers_valid=1','markers_valid=0')
  with self.assertRaises(AssertionError):self.run_decode()
 def test_missing_guard(self):
  self.m=self.m.replace('output_gain_q23=0','output_gain_q23=-65536')
  with self.assertRaises(AssertionError):self.run_decode()
 def test_tripped_guard(self):
  self.m=self.m.replace('output_gain_q23=0','output_gain_q23=-65536')
  (self.p/'t.bin_guard.json').write_text('{"tripped":true,"exit_code":0}')
  with self.assertRaises(AssertionError):self.run_decode()
if __name__=='__main__':unittest.main()
