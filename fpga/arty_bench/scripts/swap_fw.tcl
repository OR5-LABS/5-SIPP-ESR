# vivado -mode batch -source scripts/swap_fw.tcl -tclargs <routed.dcp> <firmware.mem> <out.bit> [original.mem]
# For builds that have no cells.txt yet: extracts the RAM locations, then runs swap_fw.py.
lassign $argv dcp mem bit orig
set here [file normalize [file dirname [info script]]]
set dir  [file dirname [file normalize $dcp]]
if {$orig eq ""} { set orig [file dirname $dir]/cm.mem }
open_checkpoint $dcp
source $here/write_cells.tcl
write_cells $dir/cells.txt
close_design
set ::env(UPDATEMEM) [file join $::env(XILINX_VIVADO) bin updatemem]
if {[catch {exec env -u PYTHONHOME -u PYTHONPATH -u LD_LIBRARY_PATH /usr/bin/python3 $here/swap_fw.py $dir $orig $mem $bit 2>@1} r]} { puts "ERROR: $r"; exit 1 }
puts $r
