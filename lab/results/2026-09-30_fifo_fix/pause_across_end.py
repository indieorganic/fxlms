import subprocess,os,signal,time,sys
p=subprocess.Popen(sys.argv[1:])
time.sleep(0.9)
if p.poll() is not None:raise RuntimeError('capture exited before pause')
os.kill(p.pid,signal.SIGSTOP)
try:time.sleep(0.4)
finally:os.kill(p.pid,signal.SIGCONT)
sys.exit(p.wait())
