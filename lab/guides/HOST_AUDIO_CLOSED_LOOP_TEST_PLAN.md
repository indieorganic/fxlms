# KR260–host audio closed-loop FxLMS test plan

## Purpose and wiring

Test the live FxLMS algorithm with one KR260 (`kr260_axil_dma`) and one host computer, using only the existing audio cables. Connect host stereo output to the Pmod I2S2 ADC (KR260 I2S RX), and Pmod I2S2 DAC (KR260 I2S TX) to a host audio input. Use no microphone, speaker, or second board. Use board `192.168.2.224` and `kr260_anc_tool`. Keep the [acoustic plan](ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md) separate.

| Signal | Cable/channel | Meaning |
| --- | --- | --- |
| `x` | Host output left → KR260 ADC left | Reference input to FxLMS |
| `e` | Host output right → KR260 ADC right | Simulated error microphone |
| `y` | KR260 DAC → host input | Controller output to the simulated secondary path |

Host MATLAB generates a deterministic reference `x` and disturbance `d`. For every captured DAC sample, the host evaluates a causal, signed secondary-path response `z = S_virtual * y` and sends `e = d - z` on the right output channel. The sound-card, cable, sample-rate conversion, and software buffering add delay and gain; together with `S_virtual` they form the **effective secondary path** seen by the FPGA. Measure and identify that whole path. An injection that always sends `e=d`, without using the captured `y`, is an open-loop diagnostic and cannot demonstrate ANC.

## 1. Prepare and calibrate the cable path

1. Confirm the combined app is loaded on `192.168.2.224`; find the actual register and DMA UIO numbers with `lab/scripts/board_scripts/scripts/find_uio.sh`. Run `status`, `clock-check`, and `selftest` as described in [RUNBOOK.md](RUNBOOK.md). In unattended SSH, follow its `sudo -S` procedure instead of invoking the board scripts' interactive `sudo` directly.
2. In MATLAB, enumerate audio devices and select the connected full-duplex host sound card. Start at 48 kHz, small fixed frames (for example 64 or 128 samples), and conservative playback/record gains. `audioPlayerRecorder` can play stereo blocks and capture the DAC channel in the same loop; log its underrun and overrun counts. Confirm the actual device exposes two independent output channels and that the chosen input channel receives the KR260 DAC. Do not assume the host's front-mic jack is a calibrated stereo line input.
3. Send left-only and right-only low-level pulses or band-limited tones. Use the board's `record -o cable_check.wav -n 48000 -B 24` to inspect the two raw ADC WAVs at 24 kHz; each pulse must arrive on its intended channel with little cross-talk and no clipping. Use `play` or `loopback` to confirm KR260 DAC → host capture. Record fixed host/board gains and channel polarity. The host and KR260 have independent clocks, so measure sample-rate drift across a 30-second run; align recordings by a known sync sequence and cross-correlation, not by assuming exactly two host samples per board sample.
4. On a bitstream with input-gain registers, compare the raw left/right peaks and set `--ref-gain` and `--err-gain` (0–16, unity 1) on `monitor`, `identify`, and `live-record` to bring the two core input peaks into a similar, unclipped range. For example, if the reference peak is twice the error peak, use `--ref-gain 0.5 --err-gain 1`; lower the host level first if either raw ADC channel clips. The gains apply after channel swap/polarity and before live FxLMS; `record` and `live-record` WAVs remain raw. Keep the same gains for identification and live ANC, and save them with each trial.

## 2. Measure the effective plant and timing

Start with a unity or low-gain `S_virtual` delayed FIR, then try a measured or synthetic FIR. Run a host bridge that captures KR260 DAC `y`, filters its *previously captured* blocks through `S_virtual`, and sends the response on host output right with host output left held at zero. Use a causal queue: the current output block must depend only on DAC samples already captured. **Keep the same full-duplex host stream open across identification and the following live run.** Restarting the PulseAudio capture/playback streams changed their effective latency enough to turn a successful trial into amplification with the same `shat`.

Drive a low-level DAC probe using board `play` and record the returned right ADC channel with `wav-loopback -i probe.wav -o plant_probe -B 24 -T 1000` (or an equivalent synchronized play/record run). Use an impulse-like band-limited probe, PRBS, or swept tone, with enough silence for the tail. Estimate the transfer from board playback samples to returned ADC right samples by cross-correlation/FIR fitting at the **board's 24 kHz rate**. Repeat to measure delay variation, gain, polarity, noise floor, and drift. Save the probe, host DAC capture, board capture, and fitted `S_eff`.

The online identifier stores 750 taps, about 31.25 ms at 24 kHz. The live controller has 1050 taps, about 43.75 ms. Require the useful `S_eff` response, including host buffering, to fit substantially inside the identification window and have repeatable latency. If it does not, reduce host audio buffering/use a lower-latency interface or change the test architecture before claiming closed-loop cancellation. Choose a primary disturbance `d = P*x` whose delay exceeds the measured secondary-path delay with margin, so the controller has causal advance. Begin with a stationary narrowband `x` and a simple delayed/scaled `P`; then use band-limited noise and a longer `P`.

## 3. Identify the host-emulated secondary path

Keep the same host bridge, rates, gains, and `S_virtual`; hold `x=d=0` during identification. Allow the KR260's identification probe to travel DAC → host capture → `S_virtual` → host output right → KR260 ADC right. Run:

```text
sudo ./kr260_anc_tool identify -t 30 -o shat_host.hex -g 4194304 --ref-gain REF_GAIN --err-gain ERR_GAIN -r /dev/uioREG -u /dev/uioDMA
```

Replace UIO and gain placeholders with the measured settings. Verify `id_completed` advances, `dac_peak_q23` is nonzero, `live_faults=0`, and `shat_host.hex` contains 750 taps with a meaningful nonzero response. A zero DAC peak means the identification probe was muted; reject that coefficient file. Compare its impulse shape, polarity, and delay with the independently measured `S_eff`. A coefficient file learned for the acoustic setup or Phase 4 digital plant does not represent this cable loop.

## 4. Run MATLAB closed-loop trials

Keep that same full-duplex host stream running across board start/stop. For each audio frame, capture available `y`, update the causal plant state, and queue host stereo output `[x, d - S_virtual*y]`; log `x`, `d`, captured `y`, computed `e`, frame indices/timestamps, and underrun/overrun counts. The real transport delay is part of `S_eff` measured above. Use identical deterministic `x,d` sequences and levels in repeated trials, with a sync sequence for alignment. Use the same board output gain and both input gains as identification. Start with low controller output gain and increase only while ADC/DAC remain unclipped.

```text
sudo ./kr260_anc_tool live-record -t 20 -s shat_host.hex -o cable_trial01 -g 4194304 --ref-gain REF_GAIN --err-gain ERR_GAIN -r /dev/uioREG -u /dev/uioDMA
```

`live-record` writes `<base>_left.wav`, `<base>_right.wav`, and `<base>_markers.txt`: three seconds ANC off, `-t` seconds ANC on, three seconds off (30 seconds maximum total). The board records raw ADC channels to DDR while ANC runs. Keep MATLAB's `x,d` continuous through all three segments. Run at least three matched closed-loop trials. Optionally run a separate `e=d` injection to verify signal levels and capture alignment; label it open-loop. If `shat` or host gain/latency changes, reidentify before another closed-loop trial.

## 5. Analyze and accept

Align MATLAB and board logs using the sync sequence; estimate any clock drift and resample for comparison. Check board left against sent `x`, board right against sent/computed `e`, and measured host DAC `y` against the expected signed feedback response. Use the marker file to select equal-length steady ANC-off and post-convergence ANC-on windows from the **board's right-channel WAV**. Report RMS reduction as `20*log10(rms(e_off)/rms(e_on))`, tone-bin reduction for tonal tests, and spectra for broadband tests. Compare both off baselines to detect drift; reject clipped, dropped, discontinuous, or unstable trials. Report the `x` levels and host/board gains with each result.

Use the MATLAB fixed-point FxLMS reference with the recorded `x`, fitted/identified `S_eff`, and `P` to predict the expected behavior and investigate discrepancies. Analog conversion, independent clocks, and OS buffering make sample-for-sample bit equality inappropriate here; the board's Phase 4 digital regression remains the bit-exact core check. Accept this hardware-in-the-loop result only if the identified path is stable and within 750 taps, no host underrun/overrun or board DMA/record overflow/ANC fault occurred, captured `e` agrees with the causal host-loop computation after alignment, and ANC-on reduces error consistently across matched trials. Archive MATLAB generation/analysis code and settings, probe and `S_eff`, `shat_host.hex`, host logs, board WAVs/markers, and tool output.
