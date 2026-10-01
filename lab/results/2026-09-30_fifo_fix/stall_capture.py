import subprocess,os,signal,time,sys
p=subprocess.Popen(sys.argv[1:])
try:
 for _ in range(10):
  time.sleep(0.2)
  if p.poll() is not None:break
  os.kill(p.pid,signal.SIGSTOP)
  try:time.sleep(0.05)
  finally:os.kill(p.pid,signal.SIGCONT)
finally:
 rc=p.wait()
sys.exit(rc)
