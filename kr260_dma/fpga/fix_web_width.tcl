open_project /data/fxlms/kr260_dma/fpga/kr260_fxlms/kr260_fxlms.xpr
open_bd_design [get_files kria_fxlms_kit.bd]

# blk_mem_gen's native web pin turned out to be [3:0] (byte-write-enable
# width, matching axi_bram_ctrl's 32-bit/4-byte convention) even with
# Use_Byte_Write_Enable{false} requested -- Vivado's BD automation appears
# to force this width when BRAM_PORTA/B are connected to axi_bram_ctrl.
# The 1-bit constants originally tied to it only drove bit 0, leaving
# bits[3:1] undriven -- fix with correctly-sized 4-bit constants.
set_property CONFIG.CONST_WIDTH {4} [get_bd_cells const_web_lo]
set_property CONFIG.CONST_VAL {0} [get_bd_cells const_web_lo]

create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const_web_hi
set_property -dict [list CONFIG.CONST_VAL {15} CONFIG.CONST_WIDTH {4}] [get_bd_cells const_web_hi]
set old_net [get_bd_nets -of_objects [get_bd_pins blk_mem_status/web]]
if {$old_net ne ""} { delete_bd_objs $old_net }
connect_bd_net [get_bd_pins const_web_hi/dout] [get_bd_pins blk_mem_status/web]

validate_bd_design
save_bd_design
close_project
puts "FIX_WEB_WIDTH_DONE"
