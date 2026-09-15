setws /data/fxlms/kr260_dma/fpga/dts_gen_axil_dma
repo -set /data/xgspon/ns3/dtg_out/device-tree-xlnx
platform create -name kr260_axil_dma_platform -hw /data/fxlms/kr260_dma/fpga/kr260_axil_dma_top.xsa -out /data/fxlms/kr260_dma/fpga/dts_gen_axil_dma -no-boot-bsp
domain create -name device_tree_domain -os device_tree -proc psu_cortexa53_0
bsp config dt_overlay true
bsp config dt_zocl true
platform generate
