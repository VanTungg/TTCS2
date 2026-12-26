set script_dir [file dirname [file normalize [info script]]]
set proj_dir   [file normalize "$script_dir/.."]
set img_dir    "$proj_dir/report_images"
set grab_py    "$script_dir/grab_vivado_window.py"
set python_exe "C:/Program Files/Python314/python.exe"

file mkdir $img_dir

proc wait_gui {ms} {
    set steps [expr {int($ms / 100)}]
    for {set i 0} {$i < $steps} {incr i} {
        update
        after 100
    }
    update
}

puts "=== Opening TTCS_RTL Project in GUI ==="
open_project "$proj_dir/TTCS_RTL.xpr"
wait_gui 4500

catch { exec $python_exe $grab_py --click-rel 0.285 0.688 --delay 0.5 }
wait_gui 1500
catch { exec $python_exe $grab_py --out "$img_dir/03_vivado_summary_utilization_timing.png" --delay 0.5 }

puts "=== Opening Elaborated RTL Schematic ==="
synth_design -rtl -name rtl_1
show_schematic [get_cells]
write_schematic -format pdf -orientation landscape -force "$img_dir/01_vivado_rtl_schematic.pdf"
wait_gui 4000
catch { exec $python_exe $grab_py --out "$img_dir/01_vivado_rtl_schematic.png" --delay 0.6 }
close_design
wait_gui 1000

puts "=== Opening Implemented Design ==="
open_run impl_1
wait_gui 4500
catch { exec $python_exe $grab_py --out "$img_dir/02_vivado_impl_device.png" --delay 0.6 }

report_clock_interaction -name clock_interaction_1
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -max_paths 10 -name timing_1
wait_gui 3000
catch { exec $python_exe $grab_py --out "$img_dir/04_vivado_timing_clock_interaction.png" --delay 0.6 }
close_design
wait_gui 1000

puts "=== Launching Behavioral Simulation ==="
launch_simulation
wait_gui 3000

add_wave /tb_rtl_full_system/eth_mii_rx_dv
add_wave /tb_rtl_full_system/eth_mii_rxd
add_wave /tb_rtl_full_system/eth_mii_tx_en
add_wave /tb_rtl_full_system/eth_mii_txd
add_wave /tb_rtl_full_system/ack_status
add_wave /tb_rtl_full_system/ack_dir
add_wave /tb_rtl_full_system/ack_duty
add_wave /tb_rtl_full_system/motor_pwm_out
add_wave /tb_rtl_full_system/motor_in1
add_wave /tb_rtl_full_system/motor_in2
add_wave /tb_rtl_full_system/wdt_fault_led
add_wave /tb_rtl_full_system/board_leds
add_wave /tb_rtl_full_system/btn0
add_wave /tb_rtl_full_system/dut/stat_reversing
add_wave /tb_rtl_full_system/err_cnt
add_wave /tb_rtl_full_system/pass_cnt

restart
run all
wait_gui 3000

catch { exec $python_exe $grab_py --click-rel 0.273 0.175 --delay 0.5 }
wait_gui 1500
catch { exec $python_exe $grab_py --out "$img_dir/06_vivado_sim_waveform_full.png" --delay 0.5 }

catch { exec $python_exe $grab_py --dblclick-rel 0.180 0.945 --delay 0.5 }
wait_gui 1200
catch { exec $python_exe $grab_py --click-rel 0.500 0.500 --ctrl-end --delay 0.4 }
wait_gui 1000
catch { exec $python_exe $grab_py --out "$img_dir/05_vivado_sim_console_56pass.png" --delay 0.5 }

close_sim -force
close_project
puts "=== VIVADO GUI CAPTURE COMPLETE ==="
exit 0
