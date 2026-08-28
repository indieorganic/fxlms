
#set_property PACKAGE_PIN AM6 [get_ports clk]
#set_property IOSTANDARD LVCMOS12 [get_ports clk]


# LED[0] - LED3 (blue D8) - POR done indicator
set_property PACKAGE_PIN F18 [get_ports {LED[0]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[0]}]
set_property DRIVE 4 [get_ports {LED[0]}]
set_property SLEW SLOW [get_ports {LED[0]}]

# LED[1] - LED4 (blue D7) - M55 running / UART active
set_property PACKAGE_PIN G18 [get_ports {LED[1]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[1]}]
set_property DRIVE 4 [get_ports {LED[1]}]
set_property SLEW SLOW [get_ports {LED[1]}]

# LED[2] - LED5 (blue D13) - A53 init done
set_property PACKAGE_PIN H18 [get_ports {LED[2]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[2]}]
set_property DRIVE 4 [get_ports {LED[2]}]
set_property SLEW SLOW [get_ports {LED[2]}]

# LED[3] - LED6 (blue D12) - user / sse300_manager status
set_property PACKAGE_PIN K18 [get_ports {LED[3]}]
set_property IOSTANDARD LVCMOS18 [get_ports {LED[3]}]
set_property DRIVE 4 [get_ports {LED[3]}]
set_property SLEW SLOW [get_ports {LED[3]}]

# KEY2_n - user soft reset (active-LOW, BANK48)
set_property PACKAGE_PIN G19 [get_ports RESET_BTN_n]
set_property IOSTANDARD LVCMOS18 [get_ports RESET_BTN_n]
set_property PULLTYPE PULLUP [get_ports RESET_BTN_n]


# LED outputs are slow control signals; relax output timing
set_false_path -to [get_ports {LED[*]}]

# KEY2_n: asynchronous button input (synchronised internally via 2-FF)
set_false_path -from [get_ports RESET_BTN_n]