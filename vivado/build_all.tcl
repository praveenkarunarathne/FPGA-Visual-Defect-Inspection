
set root [file normalize [file join [file dirname [info script]] ..]]

if {[file exists [file join $root vivado_build]]} {
    error "Existing build found. Use a fresh clone for a clean build."
}

source [file join $root vivado create_projects.tcl]
close_project

file mkdir [file join $root results]
file mkdir [file join $root bitstreams]

foreach {name top} {echo uart_echo_top detector nexys_top} {
    open_project [file join $root vivado_build $name $name.xpr]

    launch_runs synth_1 -jobs 4
    wait_on_run synth_1

    launch_runs impl_1 -to_step write_bitstream -jobs 4
    wait_on_run impl_1

    set run_dir [get_property DIRECTORY [get_runs impl_1]]
    set bit_file [file join $run_dir ${top}.bit]

    if {![file exists $bit_file]} {
        error "$name bitstream generation failed"
    }

    open_run impl_1

    report_timing_summary -file [file join $root results ${name}_timing.rpt]
    report_utilization -file [file join $root results ${name}_utilization.rpt]

    set timing [report_timing_summary -return_string]

    if {![string match "*All user specified timing constraints are met*" $timing]} {
        error "$name timing verification failed. Check results."
    }

    file copy -force $bit_file [file join $root bitstreams]

    close_project
    puts "BUILD AND TIMING PASSED: $name"
}

puts "ALL BUILDS COMPLETED SUCCESSFULLY"

