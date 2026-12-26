#!/usr/bin/env python3
"""make_mmi.py <cells.txt> <out.mmi> [mem words]: memory map of the instruction RAM for updatemem.
cells.txt: one line per block RAM, "name|LOC|first address|last address|LSB|MSB"."""
import sys
words = int(sys.argv[3]) if len(sys.argv) > 3 else 16384
c = []
for l in open(sys.argv[1]):
    n, loc, a0, a1, lo, hi = l.strip().split('|')
    if 'imem' in n: c.append((int(lo), int(hi), int(a0), int(a1), loc.split('_')[1], n))
c.sort()
assert [b for x in c for b in range(x[0], x[1] + 1)] == list(range(32)), 'the RAMs do not cover bits 0..31 exactly once'
assert all(x[2] == 0 and x[3] == words - 1 for x in c), 'unexpected address split'
lanes = ''.join(f'''        <BitLane MemType="RAMB32" Placement="{p}">
          <DataWidth MSB="{hi}" LSB="{lo}"/><AddressRange Begin="{a}" End="{b}"/><Parity ON="false" NumBits="0"/>
        </BitLane>
''' for lo, hi, a, b, p, n in reversed(c))
open(sys.argv[2], 'w').write(f'''<?xml version="1.0" encoding="UTF-8"?>
<MemInfo Version="1" Minor="0">
  <Processor Endianness="Little" InstPath="imem">
    <AddressSpace Name="imem" Begin="0" End="{words*4-1}">
      <BusBlock>
{lanes}      </BusBlock>
    </AddressSpace>
  </Processor>
  <Config><Option Name="Part" Val="xc7a100tcsg324-1"/></Config>
</MemInfo>
''')
print(f'{len(c)} RAMs mapped')
