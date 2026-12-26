# vivado -mode batch -source scripts/swap_fw.tcl -tclargs <routed.dcp> <firmware.mem> <out.bit>
# Puts another program into a finished bitstream (core.bit next to routed.dcp) with
# updatemem. Logic, placement, routing and timing are untouched. As a check, the original
# program is patched in first: that must reproduce core.bit exactly.
lassign $argv dcp mem bit
set here [file normalize [file dirname [info script]]]
set dir  [file dirname [file normalize $dcp]]
set tmp  $bit.tmp; file mkdir $tmp
open_checkpoint $dcp
set f [open $tmp/cells.txt w]
foreach c [get_cells -hier -filter {REF_NAME == RAMB36E1}] {
  puts $f [join [list $c [get_property LOC $c] [get_property ram_addr_begin $c] [get_property ram_addr_end $c] [get_property ram_slice_begin $c] [get_property ram_slice_end $c]] "|"]
}
close $f
close_design
exec python3 $here/make_mmi.py $tmp/cells.txt $tmp/imem.mmi
proc patch {src dst} {
  upvar tmp tmp dir dir
  set i [open $src]; set o [open $dst.mem w]; puts $o "@00000000"; puts -nonewline $o [read $i]; close $i; close $o
  exec [file join $::env(XILINX_VIVADO) bin updatemem] -force -meminfo $tmp/imem.mmi -data $dst.mem -proc imem -bit $dir/core.bit -out $dst > $dst.log 2>@1
}
proc payload {p} { set f [open $p rb]; set d [read $f]; close $f; return [string range $d [string first "\xaa\x99\x55\x66" $d] end] }
patch $dir/firmware.mem $tmp/self.bit
if {[payload $tmp/self.bit] ne [payload $dir/core.bit]} { puts "ERROR: self-check failed, memory map is wrong"; exit 1 }
patch $mem $bit
puts "RESULT firmware swapped, self-check identical"
