# FxLMS noise2 repeat — matched output-gain magnitude

Repeated the same noise pattern and capture plan as anc-engine on board
192.168.2.226, using legacy FxLMS mode 2 in the FXE2 combined image. Host
master was verified at **75%**, stimulus was the identical saved 6%-peak
noise2 WAV, and input gains were 0.5/0.5. Planned capture: 3 seconds off,
24 seconds ANC, 3 seconds off.

The preceding attempt at historical FxLMS gain −0.25 hit the DAC guard.
This repeat used **−0.015625**, matching anc-engine's +0.015625 magnitude
while retaining FxLMS polarity. The DAC limiter remained 65536 Q23 and the
external peak guard remained 58982 Q23. The FPGA raw-error guard is specific
to anc-engine mode and is not active for FxLMS.

Reused the immediately preceding FxLMS attempt's fresh 20-second identification
at +0.03125 with 0.5/0.5 inputs; files and provenance are preserved here.
FxLMS uses its existing direct SHAT-loading convention; anc-engine scales its
SHAT by live/ID gain ratio. The cores also have different numerical/adaptation
parameters, so matching output-gain magnitude does not make every controller
setting identical.

## Result: guard trip, no valid attenuation measurement

One initial silent preflight failed with `record DMA failed at frame 0`.
Its evidence is retained in `initial_preflight_failure/`. Retrying preflight
passed; ANC then ran until the external peak guard latched mute.

- Guard tripped **12.57 seconds after command start**, approximately **9.6
  seconds into ANC**.
- Maximum observed DAC peak reached **65536 Q23**, the configured limiter.
- Reference-input peak reached **4194304 Q23 after the 0.5 input gain**,
  consistent with raw reference clipping. No saved ANC WAV is available to
  inspect that interval or determine error-mic clipping.
- The tool rejected the marker contract and **did not save ANC raw WAVs**.
  No attenuation number should be inferred from this attempt.
- Final status: zero live faults, recording overflow and capture drops;
  audio clock locked. These transport checks do not make the acoustic run valid.

## Comparison with the preceding anc-engine noise test

| Configuration | Observed DAC peak Q23 | External guard | Valid attenuation result |
|---|---:|---|---|
| anc-engine, +0.015625 | 6504 | No trip | 2.59 dB overall RMS; 3.63 dB injected-band reduction |
| FxLMS, −0.25 | 62577 | Tripped at 9.81 s from command start | Unavailable |
| FxLMS, −0.015625 | 65536 | Tripped at 12.57 s from command start | Unavailable |

These results describe these specific configured trials, not a universal
ranking of the algorithms. Further FxLMS work needs a diagnostic capture that
survives protective muting and an investigation of the observed output growth;
the output limits were not raised to complete the test.

Final state: board audio disabled, gain zero, mute asserted; host playback
stopped, master volume remains 75%.

## Evidence and reproduction

`comparison.json` records both FxLMS attempts alongside the prior anc-engine
result. `analysis.json`, `summary.json`, capture/status logs and guard JSON
preserve the rejected run. Fresh-ID and preflight WAVs are available; ANC WAVs
are absent because of the tool's marker-contract rejection.

`run_noise.py` / `guard_capture.py` preserve the exact procedure. The runner
reuses identification from the preceding result directory, so obtain fresh
identification first if the physical setup changes. Copy the scripts to a new
sibling result directory before any new trial; do not overwrite this evidence.
`analyze_noise.py` deliberately refuses to report attenuation without a valid
capture.
