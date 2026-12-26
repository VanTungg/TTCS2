set script_dir [file dirname [file normalize [info script]]]
set proj_dir   [file normalize "$script_dir/.."]
set out_csv    "$proj_dir/reports/impl_sites.csv"

open_project "$proj_dir/TTCS_RTL.xpr"
open_run impl_1

set fh [open $out_csv "w"]
puts $fh "cell_name,ref_name,site"
set cells [get_cells -hierarchical -filter {IS_PRIMITIVE == 1}]
foreach c $cells {
    set s [get_property SITE $c]
    if {$s ne ""} {
        set r [get_property REF_NAME $c]
        puts $fh "$c,$r,$s"
    }
}
close $fh
puts "Exported placed primitive sites to $out_csv"
close_design
close_project
exit 0
