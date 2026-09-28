# Repeat the 300 Hz cable ANC test

Run [repeat_cable_tone_anc.py](repeat_cable_tone_anc.py) on the host connected to KR260 `192.168.2.224`. This is the electrical loop from the [2026-09-28 result](../../results/2026-09-28_cable_tone/README.md): host stereo output goes to KR260 I2S RX, and KR260 I2S TX goes to host audio input. No microphone or speaker is used.

## Before running

1. Confirm the board has the gain-enabled combined app loaded (`kr260_axil_dma_gain`) and the board tool at `/home/ubuntu/kr260_axil_dma/gain_test/kr260_anc_tool`. The tool must include the identification DAC unmute fix; its identification output must show a nonzero `dac_peak_q23`. The FPGA build must include the 4096-cycle timeout. See [the result report](../../results/2026-09-28_cable_tone/README.md) for why.
2. Confirm UIO mapping on the board: `kr260_axil_regs` was `/dev/uio6` and DMA was `/dev/uio5` during the recorded test. Use `ls /sys/class/uio/*/name` if the loaded app or mapping changed.
3. On the host, check `pactl list short sources` and `pactl list short sinks`. The default names in the script matched this lab host's analog input and stereo output. Set `--source` and `--sink` if they differ. The host output left must reach board ADC left; output right must reach board ADC right. The board DAC must reach the selected host input.
4. Install/use host Python packages `numpy`, `scipy`, and `paramiko`, plus PulseAudio commands `parec`, `pacat`, and `pactl`. Run under the same desktop audio user whose PulseAudio devices are connected. If the shell inherited PetaLinux OpenSSL/Python variables, use the `env -u ...` prefix below.

## Run

From the repo root:

```bash
export KR260_SSH_PASSWORD='kria8964'
env -u OPENSSL_ENGINES -u OPENSSL_CONF -u OPENSSL_MODULES -u PYTHONPATH \
  /usr/bin/python3 lab/scripts/host_scripts/repeat_cable_tone_anc.py \
  --out lab/results/manual_cable_tone_01
```

Use a **new output directory** for every run. The script does not overwrite old results. Defaults reproduce the successful 12-second run: 30 seconds identification, then 3 seconds ANC off, 12 seconds on, and 3 seconds off. For 20 seconds ANC, add `--anc-seconds 20`. Pass `--board`, `--tool`, `--regs`, `--dma`, `--source`, or `--sink` when the setup differs. `--help` lists all settings.

The script opens one host capture/playback stream and keeps it open from identification through the full live recording. During identification it sends the negative captured DAC signal to ADC right with ADC left silent. During live operation it sends a 300 Hz reference at 9000/32768 full scale on left and a 300 Hz disturbance at 3600/32768 on right, delayed 30 ms, plus the captured DAC signal. The script uses FPGA input gains 1.6/4 and output gain 4194304 Q1.23. If the raw input tone peaks differ on another setup, adjust `--ref-gain` and `--err-gain` while keeping both core inputs below clipping; use the same gains in identification and live mode. Changing host stream timing or gains requires a new identification run.

## Read the result

The output directory contains `identify.log`, `live-record.log`, `shat.hex`, `reference.wav`, `error.wav`, `markers.txt`, and `summary.txt`. The WAVs are the raw board ADC channels at 24 kHz, 32-bit PCM. `summary.txt` reports 300 Hz amplitudes before ANC, late during ANC, and after ANC, plus tone reduction in dB. It also prints raw WAV peaks and the host DAC capture peak.

To make a three-panel PNG (100 ms RMS level, 300 Hz tone amplitude, and error spectrum), run:

```bash
/usr/bin/python3 lab/scripts/host_scripts/plot_cable_tone_anc.py \
  --directory lab/results/manual_cable_tone_01
```

This writes `anc_result.png` and prints the plotted tone measurements. The default 300 Hz frequency can be changed with `--tone`. For the archived recordings, pass `--reference`, `--error`, and `--markers` explicitly; see [the archived result](../../results/2026-09-28_cable_tone/README.md). The plotter needs Python `numpy`, `scipy`, and `matplotlib` and runs headlessly.

The 2026-09-28 runs measured 31.3 dB reduction over 12 seconds and 69.6 dB over 20 seconds. Exact attenuation may vary because host audio buffering changes effective loop delay. A healthy run has a nonzero identification DAC peak, zero board faults, stable reference amplitude, lower late-on error amplitude, and an off-after error amplitude close to off-before. If identification fails, discard `shat.hex`; if `live-record` reports `live_faults=0x4`, treat that run as invalid. An intermittent `0x4` fault was observed in one repeat and remains under investigation.

The script itself was verified on `192.168.2.224` with its default 12-second ANC duration: identification and live capture both exited successfully, and the saved WAVs measured **31.351 dB** 300 Hz tone reduction. The error amplitude was 0.0116529 before, 0.0003154 late during ANC, and 0.0116484 after.
