# =============================================================================
# five_sipp_es_nexys_a7.tcl — Vivado batch script
#
# Invoked as:
#   vivado -mode batch -source five_sipp_es_nexys_a7.tcl -tclargs <ROOT> <BUILD_DIR>
#
# Creates an in-memory project, adds the RTL listed in five_sipp_es_nexys_a7.f and
# the XDC, sets the top module to five_sipp_es_nexys_a7, then runs synthesis only.
# Implementation / bitstream generation is left to the user — drop in
#   launch_runs impl_1 -to_step write_bitstream
# at the end to take the build all the way to a .bit file.
# =============================================================================

if {[llength $argv] != 2} {
    puts "Usage: vivado -mode batch -source five_sipp_es_nexys_a7.tcl -tclargs <ROOT> <BUILD_DIR>"
    exit 1
}

set root      [lindex $argv 0]
set build_dir [lindex $argv 1]
set fpga_dir  $root/five_sipp_es/fpga/nexys_a7

file mkdir $build_dir
cd $build_dir

# Read the .f manifest and pull each SV source into Vivado.
set fp [open $fpga_dir/five_sipp_es_nexys_a7.f r]
while {[gets $fp line] >= 0} {
    set line [string trim $line]
    if {$line eq "" || [string match "#*" $line]} { continue }
    set abs_path [file normalize $fpga_dir/$line]
    puts "read_verilog -sv $abs_path"
    read_verilog -sv $abs_path
}
close $fp

read_xdc $fpga_dir/five_sipp_es_nexys_a7.xdc

# 7-series part on the Nexys A7-100T board.
set_property part xc7a100tcsg324-1 [current_project]

# Top-level.
set_property top five_sipp_es_nexys_a7 [current_fileset]

# Elaborate + synthesize only.
synth_design -top five_sipp_es_nexys_a7 -part xc7a100tcsg324-1

# Save utilization and timing reports.
report_utilization -file $build_dir/five_sipp_es_nexys_a7_util.rpt
report_timing_summary -file $build_dir/five_sipp_es_nexys_a7_timing.rpt

# To proceed all the way to a bitstream, uncomment:
#   opt_design
#   place_design
#   route_design
#   write_bitstream -force $build_dir/five_sipp_es_nexys_a7.bit
