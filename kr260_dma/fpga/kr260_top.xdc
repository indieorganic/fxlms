# Copyright (C) 2022, Xilinx, Inc.
# Copyright (C) 2022, Advanced Micro Devices, Inc.
# SPDX-License-Identifier: Apache-2.0
#
# Base carrier-board constraint (fan control), taken from the known-good
# KR260 starter-kit project (kria_starter_kit/project_base) already built
# in this environment.

set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]

#Fan Speed Enable
set_property PACKAGE_PIN A12 [get_ports {fan_en_b}]
set_property IOSTANDARD LVCMOS33 [get_ports {fan_en_b}]
set_property SLEW SLOW [get_ports {fan_en_b}]
set_property DRIVE 4 [get_ports {fan_en_b}]

# External 25MHz oscillator feeding clk_wiz_audio (see kr260_top.sv). Pin
# and IOSTANDARD confirmed against the sibling KR260 project at
# /data/xgspon/olt-2-onu-sim/ (pinout.xdc: PACKAGE_PIN C3, IOSTANDARD
# LVCMOS18, feeding its own clk_wiz's clk_in1 directly, same pattern).
set_property PACKAGE_PIN C3 [get_ports clk_25m]
set_property IOSTANDARD LVCMOS18 [get_ports clk_25m]

# -----------------------------------------------------------------------
# 2x Pmod I2S2 (DAC/TX half only -- this design is playback-only), one
# per audioplayer_c.c channel, on the KR260 carrier board's PMOD1/PMOD2
# headers. Pin locations resolved from kr260_carrier board.xml's
# pmod1_gpio/pmod2_gpio interfaces (pmod{1,2}_pin1..4, the top signal
# row) through kr260_som's part0_pins.xml SOM240 connector pin list.
# Pin order (1..4 = mclk,lrck,sclk,sd) matches the Digilent Pmod I2S2
# JA[0..3] convention already used in the fxlms project's own zu15mini
# board XDC (i2s2_axis_engine.sv's tx_mclk/tx_lrck/tx_sclk/tx_sdout, in
# that order).
# -----------------------------------------------------------------------

# PMOD1 (channel 0)
set_property PACKAGE_PIN H12 [get_ports ch0_i2s_mclk]
set_property PACKAGE_PIN E10 [get_ports ch0_i2s_lrck]
set_property PACKAGE_PIN D10 [get_ports ch0_i2s_sclk]
set_property PACKAGE_PIN C11 [get_ports ch0_i2s_sd]

# PMOD2 (channel 1)
set_property PACKAGE_PIN J11 [get_ports ch1_i2s_mclk]
set_property PACKAGE_PIN J10 [get_ports ch1_i2s_lrck]
set_property PACKAGE_PIN K13 [get_ports ch1_i2s_sclk]
set_property PACKAGE_PIN K12 [get_ports ch1_i2s_sd]

# IOSTANDARD is LVCMOS33, not LVCMOS18: confirmed against kr260_carrier's
# board.xml, which declares every one of these 8 pins' iostandard
# explicitly (som240_1_a17/d18/d20/d21/d22/b16/b17/b18, all "LVCMOS33") --
# also consistent with the Digilent Pmod standard's own 3.3V spec. (An
# earlier version of this file used LVCMOS18 here, copied from the
# unrelated fxlms/zu15mini project's Pmod I2S2 wiring, whose FMC banks
# genuinely are 1.8V-only -- that reasoning doesn't apply to KR260's own
# PMOD headers.)
#
# XDC constraint files don't support Tcl control flow like `foreach` here
# (Vivado's parser treats each line as an independent declarative
# statement and silently skips ones it can't -- confirmed the hard way:
# an earlier foreach loop here was flagged CRITICAL WARNING and never
# applied), so each pin is spelled out explicitly instead.
set_property IOSTANDARD LVCMOS33 [get_ports ch0_i2s_mclk]
set_property SLEW SLOW [get_ports ch0_i2s_mclk]
set_property DRIVE 8 [get_ports ch0_i2s_mclk]
set_property IOSTANDARD LVCMOS33 [get_ports ch0_i2s_lrck]
set_property SLEW SLOW [get_ports ch0_i2s_lrck]
set_property DRIVE 8 [get_ports ch0_i2s_lrck]
set_property IOSTANDARD LVCMOS33 [get_ports ch0_i2s_sclk]
set_property SLEW SLOW [get_ports ch0_i2s_sclk]
set_property DRIVE 8 [get_ports ch0_i2s_sclk]
set_property IOSTANDARD LVCMOS33 [get_ports ch0_i2s_sd]
set_property SLEW SLOW [get_ports ch0_i2s_sd]
set_property DRIVE 8 [get_ports ch0_i2s_sd]
set_property IOSTANDARD LVCMOS33 [get_ports ch1_i2s_mclk]
set_property SLEW SLOW [get_ports ch1_i2s_mclk]
set_property DRIVE 8 [get_ports ch1_i2s_mclk]
set_property IOSTANDARD LVCMOS33 [get_ports ch1_i2s_lrck]
set_property SLEW SLOW [get_ports ch1_i2s_lrck]
set_property DRIVE 8 [get_ports ch1_i2s_lrck]
set_property IOSTANDARD LVCMOS33 [get_ports ch1_i2s_sclk]
set_property SLEW SLOW [get_ports ch1_i2s_sclk]
set_property DRIVE 8 [get_ports ch1_i2s_sclk]
set_property IOSTANDARD LVCMOS33 [get_ports ch1_i2s_sd]
set_property SLEW SLOW [get_ports ch1_i2s_sd]
set_property DRIVE 8 [get_ports ch1_i2s_sd]

# -----------------------------------------------------------------------
# pl_clk (M_AXIS_MM2S's ~99.999MHz domain, from PS PL0) and mclk
# (i2s2_axis_engine's axis_clk domain, ~24.575848MHz = 512*48kHz for
# sw/audioplayer_c.c's AUDIO_SAMPLE_RATE -- this engine's MCLK IS its
# axis_clk directly, LRCK=axis_clk/512, per its own header comment --
# from clk_wiz_audio, a fabric MMCM fed by the board's own external
# 25MHz oscillator on pin C3, not a second PS clock: the PS clock
# generator's discrete divider steps could only reach 24.389999MHz in
# this range, ~0.76% off 48kHz, while this MMCM reaches 24.575848MHz,
# ~0.0002% off) are genuinely independent clocks -- every signal
# crossing between them goes through axis_cdc_fifo.sv's Gray-coded async
# FIFO, not timing closure. Without this, Vivado's default STA would
# time that crossing as if synchronous.
# -----------------------------------------------------------------------
set_clock_groups -asynchronous \
  -group [get_clocks -of_objects [get_pins bd_i/zynq_ultra_ps_e_0/inst/PS8_i/PLCLK[0]]] \
  -group [get_clocks -of_objects [get_pins clk_wiz_audio_inst/inst/mmcme4_adv_inst/CLKOUT0]]
