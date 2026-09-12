The current C test requires device-tree and kernel setup for:

  - A UIO device exposing AXI DMA registers at 0xA0020000.
  - A physically contiguous udmabuf buffer accessible by the CPU and PL DMA.

  The C test polls DMA status, so DMA interrupts are not required yet.

  Add something like this to PetaLinux’s system-user.dtsi:

  /include/ "system-conf.dtsi"

  / {
      phase2_dma_uio: phase2-dma@a0020000 {
          compatible = "generic-uio";
          reg = <0x0 0xa0020000 0x0 0x10000>;
          status = "okay";
      };

      udmabuf0: udmabuf@0 {
          compatible = "ikwzm,u-dma-buf";
          device-name = "udmabuf0";
          minor-number = <0>;
          size = <0x01000000>; /* 16 MiB */
          sync-mode = <1>;
          sync-always;
      };
  };

  The exact file is normally:

  project-spec/meta-user/recipes-bsp/device-tree/files/system-user.dtsi

  Kernel configuration must include:

  CONFIG_UIO=y
  CONFIG_UIO_PDRV_GENIRQ=y

  You must also add the u-dma-buf kernel module/recipe to the PetaLinux project. The ikwzm,u-dma-buf node will not work unless that driver is installed.

  Some kernels also require this boot argument:

  uio_pdrv_genirq.of_id=generic-uio

  After boot, verify:

  ls -l /dev/uio* /dev/udmabuf*
  cat /sys/class/uio/uio4/maps/map0/addr
  cat /sys/class/uio/uio4/maps/map0/size

  cat /sys/class/u-dma-buf/udmabuf0/phys_addr
  cat /sys/class/u-dma-buf/udmabuf0/size

  Expected UIO values:

  addr: 0xA0020000
  size: 0x00010000

  Then run:

  cd sw
  make

  sudo ./phase2_dma_test \
    --uio /dev/uio4 \
    --udmabuf /dev/udmabuf0 \
    --sysfs /sys/class/u-dma-buf/udmabuf0 \
    --frames 257 \
    --iterations 100

  Important: do not also bind the same AXI DMA instance to the Linux xilinx_dma driver. The current test directly controls its registers through UIO, so the DMA node must be owned by generic-uio, not by
  two drivers simultaneously.

