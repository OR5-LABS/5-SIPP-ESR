# vivado -mode batch -source scripts/swap_fw.tcl -tclargs <routed.dcp> <firmware.mem> <out.bit>
# Replaces the instruction-memory contents in a routed design. Logic, placement, routing
# and timing stay exactly as they were.
lassign $argv dcp mem bit
open_checkpoint $dcp
set f [open $mem]; set words [split [string trim [read $f]] "\n"]; close $f
set nw [llength $words]
set cells [get_cells -hier -filter {REF_NAME == RAMB36E1 && NAME =~ *imem_rdata_reg*}]
if {[llength $cells] == 0} { set cells [get_cells -hier -filter {REF_NAME == RAMB36E1 && NAME =~ *imem_reg*}] }
if {[llength $cells] == 0} { puts "ERROR: no instruction RAM cells found"; exit 1 }
set bits 0
foreach c $cells {
  set sb [get_property ram_slice_begin $c]; set se [get_property ram_slice_end $c]
  set ab [get_property ram_addr_begin $c];  set ae [get_property ram_addr_end $c]
  set w [expr {$se - $sb + 1}]; set depth [expr {$ae - $ab + 1}]
  if {$w * $depth != 32768 || ![string is integer -strict $w]} { puts "ERROR: unexpected layout $c w=$w depth=$depth"; exit 1 }
  incr bits [expr {$w * $depth}]
  set per [expr {256 / $w}]
  set init {}
  for {set i 0} {$i < 128} {incr i} {
    set v 0
    for {set k 0} {$k < $per} {incr k} {
      set a [expr {$ab + $i * $per + $k}]
      set word [expr {$a < $nw ? "0x[lindex $words $a]" : 0}]
      set v [expr {$v | ((($word >> $sb) & ((1 << $w) - 1)) << ($k * $w))}]
    }
    lappend init [format INIT_%02X $i] [format 256'h%064llX $v]
  }
  set_property -dict $init $c      ;# one call per RAM: single INIT writes are very slow
}
if {$bits != 32 * 16384} { puts "ERROR: covered $bits bits, expected [expr {32*16384}]"; exit 1 }
puts "RESULT swapped firmware in [llength $cells] RAMs, WNS=[get_property SLACK [get_timing_paths -max_paths 1 -setup]]"
write_bitstream -force $bit
