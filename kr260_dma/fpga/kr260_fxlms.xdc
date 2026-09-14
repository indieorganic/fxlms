# Copyright (C) 2022, Xilinx, Inc.
# Copyright (C) 2022, Advanced Micro Devices, Inc.
# SPDX-License-Identifier: Apache-2.0

set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]

#Fan Speed Enable
set_property PACKAGE_PIN A12 [get_ports {fan_en_b}]
set_property IOSTANDARD LVCMOS33 [get_ports {fan_en_b}]
set_property SLEW SLOW [get_ports {fan_en_b}]
set_property DRIVE 4 [get_ports {fan_en_b}]

# External 25MHz oscillator, pin C3 -- feeds clk_wiz_audio's clk_in1.
set_property PACKAGE_PIN C3 [get_ports clk_25m]
set_property IOSTANDARD LVCMOS18 [get_ports clk_25m]

# -----------------------------------------------------------------------
# One stereo Pmod I2S2 board on PMOD1 (real DAC+ADC on one I2S bus, per
# the original zu15mini/Digilent reference), pin1..4 = DAC
# (mclk/lrck/sclk/sdata-out), pin5..8 = ADC (mclk/lrck/sclk/sdata-in).
# Pin locations and IOSTANDARD from kr260_carrier's board.xml
# (pmod1_gpio interface, pmod1_pin1..8) resolved through kr260_som's
# part0_pins.xml -- all 8 pins are LVCMOS33 (confirmed per-pin in
# board.xml, same as this project's earlier axi_mcdma design's PMOD1
# pins 1-4; pins 5-8 checked fresh for this design).
# -----------------------------------------------------------------------
set_property PACKAGE_PIN H12 [get_ports i2s_dac_mclk]
set_property PACKAGE_PIN E10 [get_ports i2s_dac_lrclk]
set_property PACKAGE_PIN D10 [get_ports i2s_dac_bclk]
set_property PACKAGE_PIN C11 [get_ports i2s_dac_sdata]
set_property PACKAGE_PIN B10 [get_ports i2s_adc_mclk]
set_property PACKAGE_PIN E12 [get_ports i2s_adc_lrclk]
set_property PACKAGE_PIN D11 [get_ports i2s_adc_bclk]
set_property PACKAGE_PIN B11 [get_ports i2s_adc_sdata]

set_property IOSTANDARD LVCMOS33 [get_ports i2s_dac_mclk]
set_property SLEW SLOW [get_ports i2s_dac_mclk]
set_property DRIVE 8 [get_ports i2s_dac_mclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_dac_lrclk]
set_property SLEW SLOW [get_ports i2s_dac_lrclk]
set_property DRIVE 8 [get_ports i2s_dac_lrclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_dac_bclk]
set_property SLEW SLOW [get_ports i2s_dac_bclk]
set_property DRIVE 8 [get_ports i2s_dac_bclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_dac_sdata]
set_property SLEW SLOW [get_ports i2s_dac_sdata]
set_property DRIVE 8 [get_ports i2s_dac_sdata]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_adc_mclk]
set_property SLEW SLOW [get_ports i2s_adc_mclk]
set_property DRIVE 8 [get_ports i2s_adc_mclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_adc_lrclk]
set_property SLEW SLOW [get_ports i2s_adc_lrclk]
set_property DRIVE 8 [get_ports i2s_adc_lrclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_adc_bclk]
set_property SLEW SLOW [get_ports i2s_adc_bclk]
set_property DRIVE 8 [get_ports i2s_adc_bclk]
set_property IOSTANDARD LVCMOS33 [get_ports i2s_adc_sdata]

# -----------------------------------------------------------------------
# pl_clk (~100MHz, MM2S/S2MM streams + control registers) and the two
# audio_clk domains (audio_clk_tx ~49.15MHz, audio_clk ~24.58MHz, both
# from clk_wiz_audio, itself fed by the external 25MHz oscillator, not a
# PS clock) are genuinely independent clocks -- every signal crossing
# between them goes through audio_cdc_fifo.sv's Gray-coded async FIFO,
# not timing closure.
# -----------------------------------------------------------------------
set_clock_groups -asynchronous \
  -group [get_clocks -of_objects [get_pins bd_i/zynq_ultra_ps_e_0/inst/PS8_i/PLCLK[0]]] \
  -group [get_clocks -of_objects [get_pins clk_wiz_audio_inst/inst/mmcme4_adv_inst/CLKOUT0]] \
  -group [get_clocks -of_objects [get_pins clk_wiz_audio_inst/inst/mmcme4_adv_inst/CLKOUT1]]
