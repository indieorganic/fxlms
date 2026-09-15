# Package kr260_axil_regs.sv as a real Vivado IP-XACT component. This is
# needed because Xilinx's DTG/zocl device-tree flow only generates a node
# for recognized BD peripherals with a real address map -- a plain
# external-port RTL module (Stage A's original approach) is completely
# invisible to it ("No PL ip's found in specified design, skip adding
# zocl node", and no pl.dtsi at all). Every other custom peripheral in
# this project (axi_gpio, axi_dma, axi_bram_ctrl) that needed UIO exposure
# was always a real packaged/cataloged BD cell -- this brings
# kr260_axil_regs.sv in line with that same, proven pattern.
create_project -force axil_regs_pkg /tmp/axil_regs_pkg -part xck26-sfvc784-2LV-c
add_files -norecurse /data/fxlms/kr260_dma/fpga/rtl/kr260_axil_regs.sv
set_property top kr260_axil_regs [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir /data/fxlms/kr260_dma/fpga/ip_repo/kr260_axil_regs \
  -vendor user.org -library user -taxonomy /UserIP -import_files -set_current true

# package_project's own auto-inference already correctly recognized the
# AXI4-Lite ports (AWADDR/AWVALID/... -- no s_axi_ prefix needed, the
# heuristic handles bare HLS-style names fine) as bus interface
# 'interface_aximm', with ACLK/ARESETN already associated. It also
# false-positived on the *data* output 'dma_sw_reset' (just because of the
# substring "reset" in its name) as a second, bogus reset-type bus
# interface -- remove that one; it's a plain register field, not a real
# reset signal.
foreach bi [ipx::get_bus_interfaces -of_objects [ipx::current_core]] {
  puts "bus interface: [get_property NAME $bi] type=[get_property BUS_TYPE_NAME $bi]"
}
ipx::remove_bus_interface dma_sw_reset [ipx::current_core]
# Same false-positive as dma_sw_reset above, now also hit by the new
# wav_fabric_reset plain register-field output (kr260_axil_dma_top.sv's
# Stage C WAV path) -- same fix, same reason.
ipx::remove_bus_interface wav_fabric_reset [ipx::current_core]

ipx::create_xgui_files [ipx::current_core]
ipx::update_checksums [ipx::current_core]
ipx::save_core [ipx::current_core]
close_project
puts "PACKAGE_AXIL_REGS_DONE"
