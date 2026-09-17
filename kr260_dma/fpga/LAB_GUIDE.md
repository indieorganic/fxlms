# Lab guide: setting up and running the KR260 live ANC system

A practical, hands-on guide for physically setting up a KR260 board for
live active noise cancellation, running secondary-path identification,
testing ANC performance, and recording real acoustic data for offline
algorithm study. For remote command-line operation once the hardware is
set up (including from a machine with only network access to the
board), see `RUNBOOK.md` in this same directory -- this guide is the
physical/procedural complement to it and assumes the same board
inventory and access pattern described there.

## 1. Hardware needed

- A Kria KR260 starter kit.
- One Digilent Pmod I2S2 board (stereo ADC + stereo DAC), plugged into
  the KR260 carrier board's **PMOD1** header (8-pin, standard Pmod
  pinout -- see `kr260_axil.xdc` for the exact pin mapping if you need
  to verify continuity).
- **Two microphone signal sources with line-level output** -- the Pmod
  I2S2's ADC input is line-level; it does not provide the bias/gain a
  bare electret mic capsule needs. Use either two powered mic preamps,
  one stereo mic preamp, or two mics with built-in line-level preamps.
- One small amplifier + speaker on the DAC output (the DAC duplicates
  the same mono antinoise signal to both L/R channels, so a mono or
  stereo amp both work; wiring to only one channel is fine).
- A TRRS (or two separate TS) breakout to bring the two mic preamp
  outputs into the Pmod I2S2's stereo line-in jack.

## 2. Channel convention and physical placement

The design's channel assignment is fixed in RTL, not switchable at
runtime via the current tool (see the caveat at the end of this
section):

| Pmod I2S2 ADC channel | Role | Signal name |
|---|---|---|
| Left (jack tip) | **Reference microphone** | `x_in` -- picks up the noise source before cancellation |
| Right (jack ring) | **Error microphone** | `err_in` -- measures the residual at the point you want quiet |

**Placement for effective cancellation**:
- Reference mic close to the noise source, so it captures the
  disturbance with minimal delay relative to when it reaches the error
  mic.
- Error mic at the target "quiet zone" -- where a listener's ear would
  be, or wherever you want the residual noise minimized.
- Speaker positioned so its acoustic path to the error mic is the
  dominant "secondary path" the system is trying to model and cancel
  through -- typically between the reference mic and the error mic, or
  colocated with the error mic depending on the physical scenario you're
  building.

**Verify the channel mapping before doing anything else**: tap or speak
into one mic at a time while running `kr260_axil_tool monitor -t 5`
(see `RUNBOOK.md` Section 5) and watch `adc_peak_q23` respond only when
the *reference* mic is active (this status field always reads the
reference/left channel specifically, never the error channel -- see
Section 4's limitation note). If it's backwards, swap the physical L/R
connections at the breakout rather than trying to fix it in software:
`kr260_axil_regs.sv` does implement a channel-swap/invert control
(`CW_AUDIO_CTRL`, bits 0-2), but `kr260_axil_tool` does not currently
expose a command-line flag for it -- it's forced off at every command's
startup (`safe_init()`). Fixing the physical wiring is the reliable
path today.

## 3. Bring-up checklist

1. Power the board, confirm the Pmod I2S2 is seated correctly (a
   mirrored connection can place power on a signal pin -- check before
   powering on if this is a first-time assembly).
2. Deploy/confirm the `kr260_axil` design is loaded and healthy
   (`RUNBOOK.md` Sections 3-4): `status` shows `version=0x46584c31 (ok)`
   and `audio_clk_locked=1`; `selftest` ends `SELFTEST_PASS`.
3. Run `clock-check` to confirm the audio clock specifically.
4. Run `monitor -t 5` with **no audio enabled yet beyond what `monitor`
   itself turns on** and confirm `adc_peak_q23` shows a plausible,
   nonzero ambient level (proves the reference mic and its preamp are
   actually live) and `dac_peak_q23=0` (output correctly silent/muted).
5. Do the channel-mapping tap test from Section 2.
6. Only then move on to `identify` or `live`.

## 4. Running path identification

```bash
sudo /tmp/kr260_axil_tool identify -t 20 -o shat.hex
```

This estimates the acoustic secondary path (DAC -> amp -> speaker ->
air -> error mic -> ADC) as a 750-tap FIR, `shat`. **No external
stimulus is needed** -- the core generates its own internal
pseudo-random probe signal and plays it out the DAC while listening on
the error mic; you just need the physical setup (Section 1-2) in place
and the room reasonably quiet otherwise, so the probe dominates over
ambient noise. 20-30 seconds is a reasonable starting duration; the
tool prints `id_completed=<count> (+<delta>)` once a second so you can
watch it progress. `-o shat.hex` saves the learned coefficients (one
6-hex-digit line per tap, 750 lines) for reuse -- feed it back in later
with `live -s shat.hex` or `load-shat -s shat.hex` instead of
re-identifying every time the path hasn't physically changed.

Re-run identification whenever the physical setup changes (mic/speaker
moved, different room, different amp gain) -- `shat` is a model of that
specific acoustic path and goes stale the moment the geometry changes.

## 5. Testing ANC performance

```bash
sudo /tmp/kr260_axil_tool live -t 15 -s shat.hex
```

Runs live FxLMS cancellation using the given `shat` for the duration
given, printing `status` once a second. **This drives the real speaker**
-- expect audible antinoise output, and at convergence for a
stationary/tonal disturbance you should hear (and, with a reference
measurement, measure) a noticeably quieter result at the error mic
location than with `live` not running.

**A real limitation of the current tooling, to be aware of**: the
`status`/`live` peak-meter fields (`adc_peak_q23`, `dac_peak_q23`) track
the reference-mic input level and the antinoise output level -- there is
no live "residual error-mic level" readout, so the running `live`
command does not itself report an attenuation number. Two practical ways
to actually quantify performance:

1. **External measurement** (works for any live acoustic scenario): put
   a second, independent recording device (phone, separate audio
   interface, SPL meter) at the error-mic location. Record a baseline
   with `live` off, then a second clip with `live -s shat.hex` running,
   under otherwise identical conditions, and compare RMS/dB offline.
2. **Digital regression, via recorded data** (repeatable, no extra
   hardware, and what this project's own acceptance testing relies on):
   record real `x[n]`/`d[n]` through this same acoustic setup (Section
   6), then run the `phase4` regression either on-board or in MATLAB.
   `phase4` prints an `ANC_PERFORMANCE` line with disturbance/residual
   RMS and attenuation in dB directly -- e.g. a recent run against this
   project's own reference vectors on real hardware reported **14.17 dB**
   attenuation, matching the MATLAB reference to the decimal place. This
   is the more rigorous number, since it characterizes the FxLMS core
   itself against a known-good MATLAB model rather than depending on how
   and where you happened to place a measurement microphone.

## 6. Recording data for algorithm study in advance

The `kr260_axil` design has no DMA and no sample-capture path by design
(register-only, see `RUNBOOK.md` Section 1) -- it cannot record raw
audio itself. To capture real `x[n]`/`d[n]` data for later offline study
(MATLAB algorithm development, generating new bit-exact reference
vectors the way this project's own `matlab/gen_fxlms_online_path_id_
bittrue_fs_fixed_v2.m` did, or just inspecting real signals), use either
the combined `kr260_axil_dma` design (RUNBOOK.md Section 7 --
`kr260_anc_tool`, `MODE=4`) or the separate `kr260_audio` design below
-- both have `axi_dma` and a WAV record command with the same CLI
syntax. `kr260_axil_dma` avoids the reflash-to-switch-designs step this
section originally described (one app, `MODE` selects live ANC vs. WAV).
Note: `record` has been observed to hang on board `192.168.2.226`
specifically, in a way that turned out to be board state rather than
either design -- a physical power cycle resolved it; see RUNBOOK.md §7
if you hit this. The steps below use `kr260_audio` as originally
written; substitute `kr260_axil_dma`/
`kr260_anc_tool` if using the combined app, in which case skip the
`unloadapp`/`loadapp kr260_audio` step (already loaded) and use
`kr260_anc_tool record` instead of `kr260_audio_tool record`. **If using
separate bitstreams, they cannot be loaded at the same time** (one FPGA
configuration at a time), so recording happens as a distinct step, not
simultaneously with `kr260_axil` live ANC.

```bash
sudo xmutil unloadapp
sudo xmutil loadapp kr260_audio
lsmod | grep udmabuf || sudo insmod ~/udmabuf/u-dma-buf.ko udmabuf0=4194304
sudo /tmp/kr260_audio_tool record -o capture -n 720000 -B 24
```

(`u-dma-buf` is the out-of-tree DMA buffer module `kr260_audio` needs;
it does not persist across reboots and must be reloaded each boot --
harmless to reload if it's already loaded and matches this size.)

`-n 720000` at 24 kHz is 30 seconds; adjust for however long a capture
you need. This produces `capture_left.wav` (reference mic) and
`capture_right.wav` (error mic), mono, 24-bit PCM, 24 kHz -- expose the
system to whatever disturbance you want to study while this runs (the
same physical placement guidance from Section 2 applies: left channel
picks up the reference/noise-source side, right channel the error/quiet
side).

Pull the files off the board (`sftp`/`scp`), then convert to the plain
decimal-integer-per-line Q1.23 text format this project's MATLAB scripts
and `kr260_axil_tool phase4` both expect (`x_q23_int.txt`-style). A
24-bit WAV PCM sample **is already** a raw Q1.23 two's-complement
integer -- no rescaling needed, just sign-extension and reformatting:

```python
import wave

def wav24_to_q23_txt(wav_path, txt_path):
    with wave.open(wav_path, "rb") as w:
        assert w.getsampwidth() == 3, "expected 24-bit PCM (record -B 24)"
        raw = w.readframes(w.getnframes())
    with open(txt_path, "w") as out:
        for i in range(0, len(raw), 3):
            v = raw[i] | (raw[i + 1] << 8) | (raw[i + 2] << 16)
            if v & 0x800000:
                v -= 0x1000000
            out.write(f"{v}\n")

wav24_to_q23_txt("capture_left.wav", "x_q23_int.txt")   # reference
wav24_to_q23_txt("capture_right.wav", "d_q23_int.txt")  # disturbance/error
```

From there the resulting `x_q23_int.txt`/`d_q23_int.txt` are drop-in
compatible with everything else in this project that consumes this
format: MATLAB offline study, or a fresh `phase4` run once paired with a
`shat`/`s_test` model (either previously identified via Section 4, or
estimated separately).

Once done recording, swap back to `kr260_axil` before resuming any live
ANC work:
```bash
sudo xmutil unloadapp
sudo xmutil loadapp kr260_axil
```

(If you're on the combined `kr260_axil_dma` design instead -- see
`RUNBOOK.md` section 7 -- none of this bitstream-swapping applies: `record`
and `live`/`loopback` share one loaded bitstream and switch between them
automatically via the `MODE` register on every command, so just run
whichever command you need next.)

## 7. Level alignment using a host-injected reference/error signal

Live acoustic mics give an unpredictable, hard-to-reproduce signal for
the one task that actually needs a *known* one: aligning ADC input gain
and DAC output level before trusting any live-ANC measurement. Instead,
play a known signal pair from a host computer's line-out directly into
the Pmod I2S2 ADC input, in place of the mics, for this calibration step
only.

**Test files**: `kr260_dma/wav/calibration/` (generated by
`matlab/gen_calibration_wav.m`, re-run it if you need to regenerate
them):
- `calibration_tone_{left,right}.wav` -- a plain 1 kHz tone pair (-6
  dBFS reference, -12 dBFS error), for straightforward level/clipping
  alignment. `shat` state doesn't matter for this one.
- `calibration_anc_demo_{left,right}.wav` -- the real Phase4 reference/
  disturbance vectors (`x_q23_int.txt`/`d_q23_int.txt`, a physically
  consistent pair -- disturbance is the reference filtered through a
  synthetic acoustic path) for actually hearing the ANC core cancel
  something meaningful once levels are aligned. **Run `live -s
  shat_final_q23_hex.txt` against this pair (the `-s` flag loads it) --
  do not run a fresh `identify` first.** The injected disturbance
  bypasses the real acoustic secondary path
  entirely (that's the point -- known, reproducible content), so a
  freshly-identified real-acoustic `shat` would be mismatched to it; the
  pre-trained `shat_final_q23_hex.txt` is the one this specific content
  was validated against in Phase4.

**Wiring**: a straight 3.5mm TRS/TRRS cable from the host computer's
headphone/line-out to the Pmod I2S2's ADC line-in jack -- tip/ring maps
directly to left/right, so this preserves the reference=left/error=right
convention from Section 2 automatically. No mic preamps needed for this
step.

**Host playback** (loop so you have time to align levels and listen):
```bash
# Linux
aplay calibration_tone_left.wav &   # if the host has separate L/R devices;
                                     # more commonly, merge left/right into one
                                     # stereo file first, e.g.:
sox calibration_tone_left.wav calibration_tone_right.wav -M calibration_tone_stereo.wav
sox calibration_tone_stereo.wav -d repeat 999   # loops until Ctrl-C

# macOS
sox calibration_tone_left.wav calibration_tone_right.wav -M calibration_tone_stereo.wav
afplay calibration_tone_stereo.wav   # re-run in a loop, or use sox as above
```
(`sox`'s `-M` merges two mono files into one stereo file, left channel
first -- same trick works for `calibration_anc_demo_*`.)

**Procedure**:
1. Bring-up checklist (Section 3): `status`/`selftest` clean,
   `clock-check` locked.
2. Connect the host to the ADC input as above; start looping
   `calibration_tone_stereo.wav`.
3. Run `sudo /tmp/kr260_anc_tool monitor -t 10` (or, for a more readable
   %FS/dBFS readout instead of a raw Q23 integer, `scripts/cal_monitor.sh
   10` from `kr260_dma/sw/board_scripts/`) and adjust the host's volume
   until `adc_peak_q23` sits at a comfortable level with headroom --
   **avoid clipping** (`adc_peak_q23` pinned near `0x7FFFFF`/8388607);
   aim for roughly -6 to -12 dBFS peak, adjusting host volume up or
   down. Either command is self-contained -- it enables the shared I2S
   front end itself for the duration and disables it again after, so
   there's no need to also have `live`/`loopback` running in another
   terminal. (A bare `status`/`cal_monitor.sh` loop with nothing else
   running will read a flat `0`/`-inf dBFS` forever, host playing or
   not -- `status` alone never enables the front end. That's a command
   sequencing issue, not a wiring problem, if you hit it.)
4. Once the reference/error levels look right, stop the tone loop and
   start looping `calibration_anc_demo_stereo.wav` instead, then run
   live ANC with the matching `shat` (the `-s` flag on `live` loads it
   itself -- no separate `load-shat` step needed):
   ```bash
   sudo /tmp/kr260_anc_tool live -t 15 -s shat_final_q23_hex.txt
   ```
   or, using `kr260_dma/sw/board_scripts/`'s `cal_live.sh` (auto-detects
   the current UIO device numbers first, and already defaults to
   `phase4_data/shat_final_q23_hex.txt` if that's where your bundle put
   it):
   ```bash
   scripts/cal_live.sh 15
   ```
   and listen at the DAC/speaker output. **Start at low `-g` (e.g. `-g
   100000`, well below unity's `1<<23`) or low host/amp volume for this
   step**: this specific pairing (`calibration_anc_demo` fed open-loop
   through `live`, where `err_in` never reflects the core's own output)
   is a genuinely unstable configuration, not a clean cancellation demo
   -- the adaptive filter diverges and `y[n]` saturates to full scale
   within well under a second (confirmed via RTL simulation, see
   `docs/kr260_axil_live_anc_port.md` section 12). Expect a loud,
   possibly harsh-sounding output, not a quiet antinoise track -- that's
   the correct, expected result for this test content/mode combination,
   not a fault. `dac_peak_q23` should be clearly nonzero (previously it
   stayed at exactly `0` due to a since-fixed bug where `shat` never
   actually survived into the live session at all, see the same section)
   -- raise `-g` from there only if you want to confirm clipping
   behavior specifically, not to try to get a "nicer" result.
5. Swap back to live acoustic mics (disconnect the host, reconnect the
   real mic preamps) before resuming normal ANC bring-up (Sections 3-5).

## 8. Test-pattern-matching flow: simulation <-> hardware loop (pattern 1, single tone)

A companion flow to Section 6, closing the loop the other way: instead of
just producing raw Q1.23 vectors for later inspection, this pairs a
known, MATLAB-generated stimulus with the project's own MATLAB FxLMS
simulator (`matlab/phase5_live_reference.m`), so you can check that real
hardware and the offline simulation agree on what the converged antinoise
should look like -- before ever touching a live `-g` gain on real
hardware. Requires the combined `kr260_axil_dma` design (`RUNBOOK.md`
section 7) so `record`/`identify` and `live` can be run back-to-back
without a bitstream swap.

Start with **pattern 1**: a single pure sine tone. It's the simplest
possible disturbance to verify alignment on -- the correct answer is
"same frequency, ~180 degree phase-shifted, some amplitude ratio,"
trivially checkable by FFT and a sinusoid phase/amplitude fit, with no
ambiguity about whether a mismatch is a real bug or just algorithmic
convergence noise on a complex signal.

**Handover note (as of this section being written)**: all the code below
(`gen_hwtest_tone_wav.m`, `load_wav_q23.m`, `load_shat_hex.m`,
`analyze_hwtest_pattern1_tone.m`, `kr260_dma/sw/host_scripts/
run_pattern1_tone.py`) is implemented and was checked as thoroughly as
possible *without* hardware or a working MATLAB in that session's own
environment (MATLAB itself hung there, likely a license-server check) --
correctness was instead verified via equivalent from-scratch Python
reimplementations of the WAV bit-exactness, hex sign-extension (cross-
checked against the real, already-committed `matlab/
matlab_out_bittrue_fixed_v2_24k/shat_final_q23_hex.txt`/`_int.txt` pair,
750/750 exact), FFT peak indexing, and sinusoid phase/amplitude-fit math.
**The end-to-end flow itself has never been run.** Whoever picks this up
next needs: a machine with a working MATLAB (to actually run
`gen_hwtest_tone_wav`/`analyze_hwtest_pattern1_tone` -- run
`load_wav_q23`/`load_shat_hex` against known-good fixtures first, e.g.
the `shat_final_q23_hex.txt` pair above, before trusting a live capture),
physical presence at the board to do the Section 1-3 hardware setup (mic/
speaker placement, channel-mapping tap test), and the board reachable per
`RUNBOOK.md` section 2. Expect the first real run to surface things a
code-only review can't catch -- timing margins in `run_pattern1_tone.py`
(`--lead-s`/`--trail-s`), whether `window_len`'s 12000-sample default
convergence window is right for a *real* acoustic secondary path (as
opposed to the synthetic ones this constant was tuned against elsewhere
in this project), and the board's documented `record` DMA-hang risk
(section 6 above / `RUNBOOK.md` section 7) actually occurring mid-flow.

**Procedure**:

1. **Board preflight** (every session): `scripts/quickcheck.sh`. Confirm
   `version=0x46584c31 (ok)`, `audio_clk_locked=1`, `SELFTEST_PASS` before
   anything else, per this project's own operational discipline (Section
   4/RUNBOOK.md section 4).
2. **Generate the tone WAV** (host, MATLAB):
   ```matlab
   gen_hwtest_tone_wav('capture_tone.wav', 1000, 15, 0.25)
   ```
   (1 kHz, 15s, amplitude 0.25 of full scale -- headroom below full scale
   for unknown acoustic gain staging.) Sanity-play it locally
   (`paplay`/`aplay`) before involving the board at all.
3. **Physical setup**: per Section 1-2 above, but the host computer's
   speaker now plays the "noise source" role the board's own DAC plays in
   Sections 4-5 -- position it near the reference mic, error mic at the
   target quiet zone. Do the channel-mapping tap test once per physical
   setup (Section 2), not per capture.
4. **Capture a real `shat`**: `scripts/anc_identify.sh 30`. This is
   **mandatory**, not optional, for this flow -- `phase5_live_reference.m`
   uses its `s` argument to close the negative-feedback term the FxLMS
   weight update depends on even when a real `disturbance` is supplied
   (see that function's own header comment), so there's no meaningful
   substitute for a real, hardware-identified path. Reusable across
   captures in the same physical setup; only re-run if the geometry
   changes (same policy as Section 4 above).
5. **Pull `shat.hex` off the board** (sftp/scp) to your host staging
   directory now, before recording.
6. **Host-play + board-record, timed together**: start
   `scripts/wav_record.sh -o capture -n <frames> -B 24` on the board
   first (over a non-blocking channel -- it blocks for its whole
   duration), where `frames = round((lead_s+duration_s+trail_s)*24000)`
   with a few seconds of `lead_s`/`trail_s` margin on either side of the
   tone's own duration (generous margin here, since you're coordinating
   two independent machines, not two threads in one process); wait
   `lead_s`, then play `capture_tone.wav` on the host; wait for `record`
   to finish. **If `record` hangs** (`S2MM_SR` stuck at `0x0`): this is
   the documented board-state issue covered in RUNBOOK.md section 7 --
   do not blind-retry, it needs a physical power cycle.
7. **Pull `capture_left.wav`/`capture_right.wav`** off the board to the
   same host staging directory as the `shat.hex`.
8. **Run the MATLAB analysis**:
   ```matlab
   summary = analyze_hwtest_pattern1_tone('.../capture', '.../shat.hex', 1000)
   ```
   Checkpoints, in order: (a) `HWTEST_FFT_CHECK` -- the captured
   reference mic's dominant FFT peak matches the known tone frequency,
   plausible amplitude; (b) `HWTEST_SIM_RESULT nr_db=...` -- positive and
   plausible (coarse "did it converge at all" gate) before trusting
   anything downstream of it; (c) `HWTEST_TONE_ANALYSIS` -- the actual
   deliverable, `phase_diff_deg` near 180 and an `amp_ratio` you can feed
   into a real `live -g ...` cancellation attempt.

Real captures from this flow (`capture_left.wav`/`capture_right.wav`,
`shat.hex`) are worth committing to `kr260_dma/wav/board_captures/` /
`kr260_dma/sw/board_scripts/shat/`, matching this project's existing
practice for real hardware captures (`mic_10s_*`, `mic_30s_*`,
`loop_test*` are all already committed there).

Once pattern 1 is aligned, later patterns (broadband noise, real
recorded environmental noise) follow the same shape -- swap the tone WAV
and the `freq_hz`-specific FFT/phase-fit checks in step 8 for whatever's
appropriate to the new stimulus; steps 1-7 are unchanged.
