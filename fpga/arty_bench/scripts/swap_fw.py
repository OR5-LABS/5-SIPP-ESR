#!/usr/bin/env python3
"""swap_fw.py <build dir> <original.mem> <new.mem> <out.bit> [<new.mem> <out.bit> ...]
Puts other programs into a finished bitstream with updatemem; logic, placement, routing and
timing are untouched. The build dir holds core.bit and cells.txt (block RAM locations).
Self-check first: patching the original program in must reproduce core.bit exactly."""
import os, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
d, orig, pairs = os.path.abspath(sys.argv[1]), sys.argv[2], sys.argv[3:]
um = os.environ.get('UPDATEMEM', 'updatemem')
t = tempfile.mkdtemp(prefix='swap_', dir=d)
subprocess.run([sys.executable, here + '/make_mmi.py', d + '/cells.txt', t + '/imem.mmi'], check=True)
def patch(mem, out):
    n = os.path.join(t, os.path.basename(out) + '.mem')
    open(n, 'w').write('@00000000\n' + open(mem).read())
    r = subprocess.run([um, '-force', '-meminfo', t + '/imem.mmi', '-data', n, '-proc', 'imem',
                        '-bit', d + '/core.bit', '-out', out], capture_output=True, text=True, cwd=t)
    if r.returncode or not os.path.exists(out): sys.exit('ERROR: updatemem failed\n' + r.stdout[-600:] + r.stderr[-300:])
def payload(p):
    b = open(p, 'rb').read(); return b[b.index(b'\xaa\x99\x55\x66'):]
patch(orig, t + '/self.bit')
if payload(t + '/self.bit') != payload(d + '/core.bit'):
    sys.exit('ERROR: self-check failed: the memory map or the original program is wrong')
for m, o in zip(pairs[::2], pairs[1::2]):
    patch(m, os.path.abspath(o)); print('RESULT', o, 'written, self-check identical')
