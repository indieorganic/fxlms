setws /data/fxlms/kr260_dma/fpga/dts_gen_fxlms
repo -set /data/xgspon/ns3/dtg_out/device-tree-xlnx
platform create -name kr260_fxlms_platform -hw /data/fxlms/kr260_dma/fpga/kr260_fxlms_top.xsa -out /data/fxlms/kr260_dma/fpga/dts_gen_fxlms -no-boot-bsp
domain create -name device_tree_domain -os device_tree -proc psu_cortexa53_0
bsp config dt_overlay true
bsp config dt_zocl true
platform generate
