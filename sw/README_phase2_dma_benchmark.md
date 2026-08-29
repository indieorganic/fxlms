# Phase-II DMA benchmark

`phase2_dma_benchmark` measures the throughput of the AXI DMA loopback using
the UIO devices exported by the PetaLinux device tree. It does not require
`u-dma-buf`, interrupts, or a kernel DMA client.

## Hardware and UIO mapping

The default devices are:

| Resource | Device | Address / purpose |
| --- | --- | --- |
| AXI DMA registers | `/dev/uio4` | `0xA0020000`, 64 KiB map |
| Reserved DDR buffer | `/dev/uio5` | `0x70000000`, 16 MiB map |

The buffer is divided into two halves. The first half is the MM2S source and
the second half is the S2MM destination. Confirm the UIO numbers after boot:

```bash
for n in /sys/class/uio/uio*/name; do echo "$n: $(cat "$n")"; done
cat /sys/class/uio/uio5/maps/map0/addr
cat /sys/class/uio/uio5/maps/map0/size
```

## Build and run

Build on the target or with the target cross compiler:

```bash
cd sw
make phase2_dma_benchmark
```

Example 16 KiB benchmark:

```bash
./phase2_dma_benchmark \
  --uio /dev/uio4 \
  --buffer-uio /dev/uio5 \
  --buffer-sysfs /sys/class/uio/uio5/maps/map0 \
  --bytes 16384 \
  --loops 100
```

Options are `--bytes`, `--loops`, `--uio`, `--buffer-uio`,
`--buffer-sysfs`, and `--timeout-ms`. The default transfer is 1 MiB and the
default loop count is 100.

## Transfer rules

The AXI DMA is configured for a 64-bit stream with data-realignment disabled.
Therefore the total byte count must be at least 8 and 8-byte aligned. The
AXI DMA length register supports at most 16,383 bytes, so larger requests are
automatically split into 16,376-byte (8-byte-aligned) chunks. Throughput is
calculated across all chunks and loops.

The benchmark resets and waits for both DMA channels, clears IOC/error status,
arms S2MM before MM2S, and uses monotonic wall-clock timing. A successful run
prints elapsed time and throughput in MiB/s and MB/s.

## Errors and diagnostics

`MM2S` and `S2MM` status values are printed when a channel reports an error or
times out. Check the UIO names and map ranges first. A `SIGBUS` during startup
usually indicates an invalid CPU access to the UIO buffer; a direct mmap probe
can distinguish that from a DMA-register problem. An S2MM status containing
`0x10` indicates an internal DMA error, commonly caused by a non-8-byte final
chunk or stale channel error status.
