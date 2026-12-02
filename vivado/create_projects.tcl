# Run in the Vivado Tcl Console: source {C:/path/to/box/vivado/create_projects.tcl}
set box_root [file normalize [file join [file dirname [info script]] ..]]
set box_build [file join $box_root vivado_build]
set box_part xc7a100tcsg324-1
if {[llength [get_parts -quiet $box_part]] != 1} {
    error "Nexys A7-100T part missing. Add Artix-7 device support to Vivado."
}
proc box_create {root build part name top file_names xdc} {
    set dir [file join $build $name]
    set xpr [file join $dir $name.xpr]
    if {[file exists $xpr]} {
        puts "Keeping existing project: $xpr"
        return
    }
    create_project $name $dir -part $part
    set rtl {}
    foreach f $file_names { lappend rtl [file join $root rtl $f] }
    add_files -norecurse $rtl
    add_files -fileset constrs_1 -norecurse [file join $root constraints $xdc]
    set_property top $top [get_filesets sources_1]
    update_compile_order -fileset sources_1
    if {$name eq "detector"} { set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1] }
    close_project
    puts "Created: $xpr"
}
if {[llength [get_projects -quiet]]} {
    error "Close the current project first (File > Close Project), then source this script again."
}
box_create $box_root $box_build $box_part echo uart_echo_top \
    {uart_echo_top.v uart_rx.v uart_tx.v} nexys_a7_echo.xdc
box_create $box_root $box_build $box_part detector nexys_top \
    {box_inspector.v image_loader.v nexys_top.v ram_edge.v ram_gray.v reply_sender.v seg7_driver.v uart_rx.v uart_tx.v vga_view.v} nexys_a7_box.xdc
open_project [file join $box_build echo echo.xpr]
