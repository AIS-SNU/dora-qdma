# DORA QDMA Driver

This repository holds the PCIe DMA driver used by [DORA](https://github.com/AIS-SNU/DORA). It is a fork of AMD's [DMA IP reference drivers](https://github.com/Xilinx/dma_ip_drivers). DORA changes only the QDMA Linux kernel driver in `QDMA/linux-kernel/`. The changed driver can reserve host memory as a disk, which the RISC-V Linux running on the FPGA uses as its root filesystem. DORA includes this repository as a submodule at `examples/common/dora-qdma`.

This README has two parts:

- **[Part 1: Instructions](#part-1-instructions)** shows how to build the driver and set up the filesystem. Start here.
- **[Part 2: Details](#part-2-details)** explains the changes, the filesystem and PCI recovery.

## Part 1: Instructions

> [!NOTE]
> In DORA, the example scripts run all of these steps for you. Follow them only to use the driver on its own.

### Requirements

| Requirement | Detail |
|---|---|
| Host | Linux with sudo access, a C toolchain and the headers for the running kernel |
| FPGA | AMD Alveo U55C programmed with a DORA bitstream. Its PF0 appears as `10ee:903f` |
| IOMMU | The card's IOMMU group must use translated DMA (`DMA` or `DMA-FQ` in `/sys/bus/pci/devices/<PCI address>/iommu_group/type`) |

The commands below use the PCI address `0000:3b:00.0`. Replace it with your card's address from `lspci -d 10ee:`. The driver names the card after its address, so `0000:3b:00.0` becomes `qdma3b000`. The comments beside the commands show what to replace: `<PCI address>` is the card's address and `<device name>` is the driver's name for it.

### 1. Build the driver and dma-ctl

```sh
cd QDMA/linux-kernel
make driver MODULE=pf
make -C apps dma-ctl
```

This builds `bin/qdma-pf.ko` and `bin/dma-ctl`. Run the remaining steps from `QDMA/linux-kernel/` too.

### 2. Load the driver

```sh
sudo insmod bin/qdma-pf.ko
sudo bin/dma-ctl dev list        # lists qdma3b000 with 0000:3b:00.0
```

The driver binds to the card on its own. If the card is not listed, bind it with `echo 0000:3b:00.0 | sudo tee /sys/bus/pci/drivers/qdma-pf/bind`.

### 3. Reserve host memory for the filesystem

Write the size in GiB, from 1 to 128:

```sh
echo 32 | sudo tee /sys/bus/pci/devices/0000:3b:00.0/qdma/fs_alloc_gib  # echo <GiB> | … /<PCI address>/qdma/fs_alloc_gib
sudo blockdev --getsize64 /dev/qdma3b000-buf                            # /dev/<device name>-buf; prints: 34359738368
```

The reserved memory appears as the disk `/dev/qdma3b000-buf`, owned by the host.

### 4. Start DMA queue 0

DORA's host tools use memory-mapped queue 0 in both directions. If `qmax` reads 0, set it first:

```sh
cat /sys/bus/pci/devices/0000:3b:00.0/qdma/qmax                  # … /<PCI address>/qdma/qmax
echo 100 | sudo tee /sys/bus/pci/devices/0000:3b:00.0/qdma/qmax  # … /<PCI address>/qdma/qmax; only if it printed 0
for dir in h2c c2h; do
    sudo bin/dma-ctl qdma3b000 q add idx 0 mode mm dir $dir      # dma-ctl <device name> q add …
    sudo bin/dma-ctl qdma3b000 q start idx 0 dir $dir            # dma-ctl <device name> q start …
done
```

The queue appears as `/dev/qdma3b000-MM-0`.

### 5. Write the filesystem and give it to the FPGA

Keep the RISC-V CPU waiting in its boot ROM until this step finishes:

```sh
sudo dd if=rootfs.ext4 of=/dev/qdma3b000-buf bs=1M conv=nocreat,notrunc,fsync status=progress  # dd if=<filesystem image> of=/dev/<device name>-buf …
sudo blockdev --flushbufs /dev/qdma3b000-buf  # /dev/<device name>-buf
sudo scripts/fs_owner.sh 0000:3b:00.0 fpga    # fs_owner.sh <PCI address> fpga; prints: fpga
```

The RISC-V Linux can now use the filesystem. While the FPGA owns it, the host cannot open the disk.

### 6. Give the filesystem back to the host

Shut down the RISC-V Linux first. Then:

```sh
sudo scripts/fs_owner.sh 0000:3b:00.0 host   # fs_owner.sh <PCI address> host; prints: host
```

Without `host` or `fpga`, the script only prints the current owner: `host`, `fpga`, or `none` if no memory is reserved.

---

## Part 2: Details

Nothing below is needed to follow the instructions. It explains what DORA changes in the driver and how the filesystem behaves.

### Directory structure

```text
dora-qdma/
├── QDMA/
│   ├── linux-kernel/         QDMA Linux driver with the DORA changes
│   │   ├── driver/           Kernel module (qdma-pf)
│   │   ├── apps/             Host tools, including dma-ctl
│   │   └── scripts/          Filesystem ownership script and AMD's test scripts
│   ├── DPDK/                 AMD's DPDK driver, unchanged
│   └── windows/              AMD's Windows driver, unchanged
├── XDMA/                     Other AMD drivers, unchanged and not used by DORA
├── XVSEC/                    Same
├── MDB5/                     Same
└── docs/                     AMD's driver documentation
```

### What DORA changes

All changes are in `QDMA/linux-kernel/`, in one commit on top of AMD's `a918c51`.

| Change | Files |
|---|---|
| Host-memory disk: the `fs_alloc_gib` attribute reserves the memory, creates `/dev/qdma<id>-buf` and tells the FPGA where the memory is | `driver/libqdma/xdev.c`, `driver/src/qdma_mod.c` |
| Ownership: the `fs_owner` attribute and `scripts/fs_owner.sh` | `driver/libqdma/xdev.c`, `driver/src/qdma_mod.c`, `scripts/fs_owner.sh` |
| PCI recovery: queue and control requests are refused while the card recovers | `driver/src/cdev.c`, `driver/src/nl.c`, `driver/libqdma/libqdma_export.c` |
| `dma-ctl reg write` no longer reads the register back after writing | `apps/dma-utils/dmactl_reg.c` |
| `make clean` also removes leftover object files | `Makefile` |

### Host-memory filesystem

The RISC-V CPU sees the filesystem at its MMIO address `0x280000000`. The Linux kernel on the FPGA maps that address as a PHRAM disk.

- **Reserving:** the driver accepts 1–128 whole GiB on PF0. Linux allocates DMA addresses for the card in a translated IOMMU domain. The driver checks that the whole filesystem is reachable in one consecutive DMA range, then writes `dma_base - 0x280000000` to BAR2 offsets `0x00` (low) and `0x04` (high). The FPGA adds this offset to the CPU's address. Too little RAM or DMA address space makes the reservation fail.
- **Size:** `fs_alloc_gib` reads 0 until the disk exists. Writing the same size again reapplies the offset and keeps the image. A different size returns `EBUSY` while memory is reserved. The guest's PHRAM window must fit inside the reservation.
- **Failures:** if setting the offset or creating the disk fails after the memory is reserved, write the same size again to reuse that memory. Existing QDMA queues keep their configuration.

### Ownership

| Owner | Meaning |
|---|---|
| `none` | No memory is reserved |
| `host` | The host can open the disk. New reservations start here |
| `fpga` | The FPGA uses the filesystem. New host opens of the disk return `EBUSY` |

Switching to `fpga` requires every host open of the disk to be closed. Switching to `host` is your confirmation that the FPGA has stopped using the filesystem. Each switch synchronizes the DMA buffer on the host.

### PCI recovery and unloading

Keep the RISC-V CPU idle during PCI recovery.

- **Function reset:** keeps the filesystem image and ownership, and replays the offset.
- **Slot reset:** invalidates the hardware queue contexts, so the driver blocks further queue access. Close the queue files, stop the guest, unbind the function and bind it again. Then repeat the filesystem and queue setup. Unbinding discards the filesystem image. A permanently failed PCI function may need to be re-enumerated or power-cycled first.
- **Unloading:** unbind each PF with reserved memory before you unload the module. On removal, the driver disables bus mastering and checks for outstanding transactions. If a function reset and a second check both fail, it revokes the DMA mapping and keeps the memory pinned. It checks an unbound card again in the background and on the next QDMA bind at that PCI address. If the hardware stays inaccessible, the memory can stay pinned until the host reboots.

### Upstream AMD drivers

The other drivers come unchanged from AMD's [dma_ip_drivers](https://github.com/Xilinx/dma_ip_drivers):

| Driver | Folder | Documentation |
|---|---|---|
| QDMA: PCIe multi-queue DMA for UltraScale+ devices, with Linux, DPDK and Windows drivers | `QDMA/` | [QDMA reference drivers](https://xilinx.github.io/dma_ip_drivers/) |
| XVSEC: Xilinx PCIe vendor-specific extended capabilities | `XVSEC/` | [XVSEC Linux driver](https://xilinx.github.io/dma_ip_drivers/) |
| MDB5: integrated DMA and bridge block for PCIe 5.0 | `MDB5/` | [MDB5 Linux driver](https://xilinx.github.io/dma_ip_drivers/master/MDB5/linux-kernel/software_docs/index.html) · [Migrating from QDMA](https://xilinx.github.io/dma_ip_drivers/master/MDB5/linux-kernel/migration_docs/toc.html) |

AMD answers questions about its drivers on the [Xilinx PCIe forum](https://forums.xilinx.com/t5/PCIe-and-CPM/bd-p/PCIe).

### License

The DORA changes keep the license of the files they modify. The QDMA Linux driver is dual licensed under the [BSD license](QDMA/linux-kernel/LICENSE) and the [GNU GPL](QDMA/linux-kernel/COPYING).
