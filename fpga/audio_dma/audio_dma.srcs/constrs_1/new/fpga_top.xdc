set_property IOSTANDARD LVCMOS18 [get_ports {LED[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports RESET_BTN_n]

set_property PACKAGE_PIN F18 [get_ports {LED[0]}]
set_property PACKAGE_PIN G19 [get_ports RESET_BTN_n]
set_property PACKAGE_PIN G18 [get_ports {LED[1]}]
set_property PACKAGE_PIN H18 [get_ports {LED[2]}]
set_property PACKAGE_PIN K18 [get_ports {LED[3]}]

# -----------------------------------------------------------------------------
# Pmod I2S2 through ZU15MINI FMC and FL1010-V J3
#
# FL1010-V J14 must select 3.3 V on the expansion-header side.  The FPGA-side
# FMC banks are 1.8 V, so all eight signals use single-ended LVCMOS18 (not LVDS).
# Pmod I2S2 JP1 must be in SLV mode; the FPGA drives both ADC and DAC clocks.
# -----------------------------------------------------------------------------

# DAC / stereo line-out: Pmod J1 pins 1..4 -> FL1010-V J3 pins 3..6
set_property PACKAGE_PIN AA1 [get_ports i2s_dac_mclk]
set_property PACKAGE_PIN AA2 [get_ports i2s_dac_lrclk]
set_property PACKAGE_PIN Y1 [get_ports i2s_dac_bclk]
set_property PACKAGE_PIN Y2 [get_ports i2s_dac_sdata]

# ADC / stereo line-in: Pmod J1 pins 7..10 -> FL1010-V J3 pins 7..10
set_property PACKAGE_PIN V7 [get_ports i2s_adc_mclk]
set_property PACKAGE_PIN V8 [get_ports i2s_adc_lrclk]
set_property PACKAGE_PIN Y3 [get_ports i2s_adc_bclk]
set_property PACKAGE_PIN Y4 [get_ports i2s_adc_sdata]

set_property IOSTANDARD LVCMOS18 [get_ports i2s_dac_mclk]
set_property IOSTANDARD LVCMOS18 [get_ports i2s_dac_lrclk]
set_property IOSTANDARD LVCMOS18 [get_ports i2s_dac_bclk]
set_property IOSTANDARD LVCMOS18 [get_ports i2s_dac_sdata]
set_property IOSTANDARD LVCMOS18 [get_ports i2s_adc_mclk]
set_property IOSTANDARD LVCMOS18 [get_ports i2s_adc_lrclk]
set_property IOSTANDARD LVCMOS18 [get_ports i2s_adc_bclk]
set_property IOSTANDARD LVCMOS18 [get_ports i2s_adc_sdata]

# Slow edges and modest drive strength reduce ringing across the FMC adapter
# and short jumper wires.  These properties apply only to FPGA outputs.
set_property SLEW SLOW [get_ports i2s_dac_mclk]
set_property SLEW SLOW [get_ports i2s_dac_lrclk]
set_property SLEW SLOW [get_ports i2s_dac_bclk]
set_property SLEW SLOW [get_ports i2s_dac_sdata]
set_property SLEW SLOW [get_ports i2s_adc_mclk]
set_property SLEW SLOW [get_ports i2s_adc_lrclk]
set_property SLEW SLOW [get_ports i2s_adc_bclk]

set_property DRIVE 8 [get_ports i2s_dac_mclk]
set_property DRIVE 8 [get_ports i2s_dac_lrclk]
set_property DRIVE 8 [get_ports i2s_dac_bclk]
set_property DRIVE 8 [get_ports i2s_dac_sdata]
set_property DRIVE 8 [get_ports i2s_adc_mclk]
set_property DRIVE 8 [get_ports i2s_adc_lrclk]
set_property DRIVE 8 [get_ports i2s_adc_bclk]

set_false_path -from [get_clocks clk_pl_0] -to [get_clocks -of_objects [get_pins audio_mmcm_i/clk_wiz_inst/inst/mmcme4_adv_inst/CLKOUT0]]
set_false_path -from [get_clocks -of_objects [get_pins audio_mmcm_i/clk_wiz_inst/inst/mmcme4_adv_inst/CLKOUT0]] -to [get_clocks clk_pl_0]
