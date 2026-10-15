# TCAR attribution and download scope

Source: **DEMAND: a collection of multi-channel recordings of acoustic noise in diverse environments**, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent.

- Dataset: https://zenodo.org/records/1227121
- Download: https://zenodo.org/records/1227121/files/TCAR_48k.zip?download=1
- License: **Creative Commons Attribution-ShareAlike 3.0 Unported**, https://creativecommons.org/licenses/by-sa/3.0/
- Retrieved 2026-10-15.

The complete first audio member, `TCAR/ch08.wav`, was extracted from the sequential archive download. Its uncompressed length and ZIP CRC32 were verified. The original five-minute, 48 kHz mono WAV is preserved as `ch08.wav`; hashes are in `provenance.json`.

The remaining 15 channels were not downloaded. `TCAR_48k.first_member.zip.part` contains the archive prefix through the complete first WAV member (23,378,985 bytes), **not a complete ZIP archive**. The full-archive MD5 has not been verified. `../prepare.py` parses this prefix and verifies the individual member CRC before preparing playback.

Adaptations in this result directory are distributed under CC BY-SA 3.0: the first 45 seconds were resampled to 24 kHz, DC removed, scaled by a constant to 6% peak, and given 50 ms endpoint fades. The explicitly labelled `../bandlimited/` variant additionally applies a sixth-order Butterworth 180–1000 Hz forward/backward bandpass before peak normalization. These are modifications of the source, not original unprocessed recordings.
