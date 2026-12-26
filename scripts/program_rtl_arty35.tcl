set script_dir [file dirname [file normalize [info script]]]
set root_dir   [file normalize "$script_dir/.."]
set bit_run    "$root_dir/TTCS_RTL.runs/impl_1/top_rtl_motor_eth.bit"
set bit_prebuilt "$root_dir/bitstream/top_rtl_motor_eth.bit"

if {[file exists $bit_run]} {
    set bit_file $bit_run
} elseif {[file exists $bit_prebuilt]} {
    set bit_file $bit_prebuilt
} else {
    puts "ERROR: Bitstream not found at $bit_run or $bit_prebuilt"
    exit 1
}

puts "=== Connecting to hw_server ==="
connect

set fpga_targets [targets -nocase -filter {name =~ "*xc7a35t*"}]
if {[string trim $fpga_targets] eq ""} {
    puts "ERROR: Khong tim thay board Arty A7-35T (xc7a35t) qua JTAG!"
    disconnect
    exit 2
}

puts "=== Programming FPGA Bitstream: $bit_file ==="
targets -set -nocase -filter {name =~ "*xc7a35t*"}
fpga -file $bit_file
after 500
puts "=== DONE! FPGA Hardware Active (IP: 192.168.1.10, UDP: 5005/5006) ==="

disconnect
exit 0
