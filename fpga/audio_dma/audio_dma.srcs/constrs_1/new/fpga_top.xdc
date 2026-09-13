set_property IOSTANDARD LVCMOS18 [get_ports {LED[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports RESET_BTN_n]

# ZU15MINI X6: external 100 MHz differential PL oscillator (schematic
# PL_CLK_P/N, package pins AL8/AL7).  This clock feeds only audio_mmcm;
# design_1's PS-generated pl_clk remains the AXI/control clock.
set_property PACKAGE_PIN AL8 [get_ports PL_CLK_P]
set_property PACKAGE_PIN AL7 [get_ports PL_CLK_N]
set_property IOSTANDARD LVDS [get_ports {PL_CLK_P PL_CLK_N}]
create_clock -name x6_pl_clk_100m -period 10.000 [get_ports PL_CLK_P]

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

# pl_clk, the two audio clocks (both from clk_wiz_0: CLKOUT0 = RX
# ~24.57265MHz, CLKOUT1 = TX ~49.14530MHz, an exact 2:1 ratio since both
# come from the same MMCM's VCO -- see audio_mmcm.sv's header comment),
# and axis_clk (clk_wiz_loopback, ~22.59MHz, LOOPBACK_CTRL's standalone
# 44.1kHz engine -- see i2s2_axis_engine.sv) are all genuinely independent
# domains from pl_clk's and each other's perspective -- every signal
# crossing between them goes through a hand-built synchronizer (2-flop
# for control bits -- e.g. LOOPBACK_VOLUME into axis_clk via
# axis_volume_controller.sv's own vol_sync_r chain -- or
# audio_cdc_fifo.sv's Gray-coded async FIFO for data; see
# fpga_top.sv/audio_dac_cdc_upsample.sv), not timing closure. Without
# this, Vivado's default STA times inter-clock paths as if synchronous
# (see "This design has multiple clocks..." warning), which produced
# spurious large setup/hold violations each time an additional
# independent clock was added. CLKOUT0 and CLKOUT1 are deliberately left
# OUT of this exception and in the same group as each other: being
# phase-coherent siblings of one MMCM with a fixed integer divide ratio,
# Vivado can (and should) time that relationship normally rather than
# needing a hand-verified exception, which audio_dac_cdc_upsample.sv's
# 2x-hold logic already assumes is exact.
set_clock_groups -asynchronous \
  -group [get_clocks clk_pl_0] \
  -group [get_clocks -of_objects [get_pins {audio_mmcm_i/clk_wiz_0_inst/inst/mmcme4_adv_inst/CLKOUT0 audio_mmcm_i/clk_wiz_0_inst/inst/mmcme4_adv_inst/CLKOUT1}]] \
  -group [get_clocks -of_objects [get_pins clk_wiz_loopback_inst/inst/mmcme4_adv_inst/CLKOUT0]]
