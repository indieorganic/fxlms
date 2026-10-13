# Latest ANC image deployed to 192.168.1.138

Loaded `kr260_axil_dma_drain` and built its matching tool on-device with aarch64 gcc. Verified installed bitstream SHA-256 `d8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03` against the build manifest.

Selftest, audio clock check, and 513-frame stereo recording passed. Final audio clock locked; zero live faults and recording overflow. Dynamic UIO discovery: registers /dev/uio6, DMA /dev/uio5. Tool: /home/ubuntu/kr260_axil_dma/drain_test/kr260_anc_tool.

No acoustic ANC test performed. Speaker output disabled; boot-default configuration subsequently updated as described below. See deployment.json, build_manifest.json, session.txt and the two short recording WAVs.

## Boot default

Set `/etc/dfx-mgrd/default_firmware` to `kr260_axil_dma_drain` and enabled `dfx-mgr.service`. Previous config backed up as `/etc/dfx-mgrd/default_firmware.before-drain-20261013`. Unloaded the app and restarted the manager; it automatically loaded the drain image. Selftest passed, audio clock locked, zero live faults. No full board reboot performed. See boot_default.json and boot_default_session.txt.
