# =============================================================================
# five_sipp_es_arty_a7.tcl — Vivado batch flow to a BITSTREAM for the Arty A7-100T.
#   vivado -mode batch -source five_sipp_es_arty_a7.tcl -tclargs <REPO> <BUILD_DIR>
#
# <REPO> is this repository. Before running, copy a firmware image to
# <BUILD_DIR>/firmware.mem (the IRAM $readmemh init), for example:
#   python3 programs/build_smoke.py && cp programs/build/smoke.hex <BUILD_DIR>/firmware.mem
# (The .mem must be one 32-bit hex word per line — same format as our .hex.)
# =============================================================================
if {[llength $argv] != 2} {
  puts "Usage: vivado -mode batch -source five_sipp_es_arty_a7.tcl -tclargs <REPO> <BUILD_DIR>"
  exit 1
}
set root      [lindex $argv 0]
set build_dir [lindex $argv 1]
set fpga_dir  $root/fpga/arty_a7
set part      xc7a100tcsg324-1

file mkdir $build_dir
cd $build_dir

# read RTL from the .f manifest
set fp [open $fpga_dir/five_sipp_es_arty_a7.f r]
while {[gets $fp line] >= 0} {
  set line [string trim $line]
  if {$line eq "" || [string match "#*" $line]} { continue }
  read_verilog -sv [file normalize $fpga_dir/$line]
}
close $fp

read_xdc $fpga_dir/five_sipp_es_arty_a7.xdc
set_property part $part [current_project]
set_property top five_sipp_es_arty_a7 [current_fileset]

# make firmware.mem discoverable by $readmemh
add_files -norecurse $build_dir/firmware.mem
set_property file_type {Memory Initialization Files} [get_files firmware.mem]

synth_design -top five_sipp_es_arty_a7 -part $part
opt_design
place_design
route_design
report_utilization     -file $build_dir/util.rpt
report_timing_summary  -file $build_dir/timing.rpt
if {[get_property SLACK [get_timing_paths -max_paths 1 -setup]] < 0} { puts "ERROR: timing not met"; exit 1 }
write_bitstream -force  $build_dir/five_sipp_es_arty_a7.bit
puts "DONE: $build_dir/five_sipp_es_arty_a7.bit"
# Program: open_hw_manager; or  openFPGALoader -b arty_a7_100t five_sipp_es_arty_a7.bit
