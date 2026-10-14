# anc-engine provenance

Source: https://github.com/shahirAhmed06/anc-engine
Revision: `dccd0f13ee2a3b462628ede64b141d3099c7cda2`
License: Apache-2.0; original LICENSE and NOTICE retained here.

`anc_core.c` and `anc_core.h` are unmodified upstream source, used as the
independent executable reference for the FPGA port. The regression script
creates a temporary configured copy: 1024 controller taps, 750 secondary-path
taps, 24 kHz, gradient shift 34 (step divided by 32), and a widened filtered-x
accumulator to avoid signed overflow
with long measured paths. The RTL is a derivative implementation with those
changes, Q1.23/Q15 interface conversion, and sequential hardware scheduling.
The original 32/16-tap, 16 kHz configuration is also checked in simulation.
