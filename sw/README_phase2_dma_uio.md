# Phase-II DMA test using UIO only

The Phase-II test does not require `u-dma-buf`. It can expose a fixed,
device-tree-reserved DDR window as a second `generic-uio` device:

| UIO region | Purpose |
|---|---|
| `phase2-axi-dma` | AXI DMA registers at `0xA0020000` |
| `phase2-dma-buffer` | Uncached 16 MiB DDR window at `0x70000000` |

Copy the contents of `system-user-uio-dma.dtsi` into the PetaLinux
`project-spec/meta-user/recipes-bsp/device-tree/files/system-user.dtsi` file.
Before using the example address, confirm that the board has DDR at
`0x70000000` and that no TF-A, PMU, remoteproc, framebuffer, or other reserved
region overlaps `0x70000000..0x70ffffff`.

Enable these kernel options:

```text
CONFIG_UIO=y
CONFIG_UIO_PDRV_GENIRQ=y
```

Some kernel configurations also require this boot argument:

```text
uio_pdrv_genirq.of_id=generic-uio
```

After rebuilding and booting PetaLinux, identify the UIO numbers by name; their
numeric order is not guaranteed:

```sh
for u in /sys/class/uio/uio*; do
    printf '%s: ' "$(basename "$u")"
    cat "$u/name"
done
```

Check the two mappings:

```sh
cat /sys/class/uio/uio4/maps/map0/addr
cat /sys/class/uio/uio4/maps/map0/size
cat /sys/class/uio/uio6/maps/map0/addr
cat /sys/class/uio/uio6/maps/map0/size
```

Build and run, substituting the discovered UIO indices if necessary:

```sh
cd sw
make
sudo ./phase2_dma_test \
    --uio /dev/uio4 \
    --buffer-uio /dev/uio6 \
    --buffer-sysfs /sys/class/uio/uio6/maps/map0 \
    --frames 257 \
    --iterations 100
```

The reserved-memory `no-map` property prevents the normal Linux page allocator
from using the buffer. `generic-uio` maps the region uncached, so the program
uses memory barriers but does not require cache-maintenance ioctls or sysfs
attributes. This is slower than cached/coherent DMA memory, but it is suitable
for Phase-II functional verification.

Do not remove `no-map`, expose ordinary Linux RAM through UIO, or select a
buffer address dynamically. Doing so can allow Linux and the DMA test to modify
the same memory and corrupt the running system.
