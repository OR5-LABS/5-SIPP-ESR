proc write_cells {file} {
  set f [open $file w]
  foreach c [get_cells -hier -filter {REF_NAME == RAMB36E1}] {
    puts $f [join [list $c [get_property LOC $c] [get_property ram_addr_begin $c] [get_property ram_addr_end $c] [get_property ram_slice_begin $c] [get_property ram_slice_end $c]] "|"]
  }
  close $f
}
