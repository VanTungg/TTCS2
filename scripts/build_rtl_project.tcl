set script_dir [file dirname [file normalize [info script]]]
set proj_dir   [file normalize "$script_dir/.."]
set proj_name  "TTCS_RTL"

puts "=== Creating Vivado project $proj_name in $proj_dir ==="
create_project $proj_name $proj_dir -part xc7a35ticsg324-1L -force
catch { set_property board_part digilentinc.com:arty-a7-35:part0:1.1 [current_project] }

set rtl_files [glob -nocomplain "$proj_dir/rtl/*.v"]
add_files -fileset sources_1 $rtl_files
set_property top top_rtl_motor_eth [get_filesets sources_1]

add_files -fileset constrs_1 "$proj_dir/constrs/arty_a7_35t_rtl.xdc"

add_files -fileset sim_1 "$proj_dir/sim/tb_rtl_full_system.v"
set_property top tb_rtl_full_system [get_filesets sim_1]
set_property verilog_define {SIM_FAST_CLK=1} [get_filesets sim_1]

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "=== Running Synthesis (synth_1) ==="
reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    error "ERROR: Synthesis failed! Status: [get_property STATUS [get_runs synth_1]]"
}

puts "=== Running Implementation & Write Bitstream (impl_1) ==="
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "ERROR: Implementation/Bitstream failed! Status: [get_property STATUS [get_runs impl_1]]"
}

set rpt_dir "$proj_dir/reports"
file mkdir $rpt_dir
open_run impl_1
report_utilization -file "$rpt_dir/utilization.rpt"
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -max_paths 10 -file "$rpt_dir/timing_summary.rpt"
report_clock_interaction -file "$rpt_dir/clock_interaction.rpt"
report_power -file "$rpt_dir/power.rpt"
report_drc -file "$rpt_dir/drc.rpt"

set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
set tns [get_property STATS.TNS [get_runs impl_1]]
set bit_path "$proj_dir/TTCS_RTL.runs/impl_1/top_rtl_motor_eth.bit"
puts "=== BUILD COMPLETE ==="
puts "Bitstream: $bit_path (exists=[file exists $bit_path])"
puts "Timing: WNS=$wns ns | TNS=$tns ns | WHS=$whs ns"

close_project
exit 0
