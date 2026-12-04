# Xilinx DMA IP Reference drivers

## Xilinx QDMA

The Xilinx PCI Express Multi Queue DMA (QDMA) IP provides high-performance direct memory access (DMA) via PCI Express. The PCIe QDMA can be implemented in UltraScale+ devices.

Both the linux kernel driver and the DPDK driver can be run on a PCI Express root port host PC to interact with the QDMA endpoint IP via PCI Express.

### Getting Started

* [QDMA Reference Drivers Comprehensive documentation](https://xilinx.github.io/dma_ip_drivers/)

### DORA host-backed filesystem

With the DORA bitstream, hold the guest in its boot ROM and load `qdma-pf`. Enable a filesystem on PF0 of the selected FPGA by writing the size in GiB. Configure the QDMA queues separately.

```sh
echo 32 | sudo tee /sys/bus/pci/devices/0000:be:00.0/qdma/fs_alloc_gib
cat /sys/bus/pci/devices/0000:be:00.0/qdma/fs_alloc_gib
sudo blockdev --getsize64 /dev/qdmabe000-buf
```

The driver accepts 1–128 whole GiB. Linux allocates DMA addresses for the selected function in a translated IOMMU domain. The driver checks that every filesystem byte is reachable in one consecutive DMA range, then writes `dma_base - 0x280000000` to BAR2 offsets `0x00` (low) and `0x04` (high). A successful enable exposes the requested capacity in `/dev/qdma<BDF>-buf`. Insufficient RAM or DMA address space can cause enable to fail.

The attribute reads zero until the disk is registered. If bridge programming or disk registration fails after the DMA window is reserved, retry the same size to reuse that RAM. Existing QDMA queues keep their configuration. Writing the same size to an enabled disk reapplies the bridge offset and preserves the image. A different size returns `EBUSY` while the window is reserved. The guest PHRAM window must fit inside the allocation. New allocations belong to the host. Close the host disk after writing the image, then hand it to the FPGA before waking the guest.

```sh
cd QDMA/linux-kernel/scripts
./fs_owner.sh 0000:be:00.0         # Show none, host, or fpga
sudo ./fs_owner.sh be fpga         # Requires all host disk opens to be closed
sudo ./fs_owner.sh be host         # Only after FPGA filesystem access has stopped
```

The script writes the PF’s `qdma/fs_owner` attribute. While the owner is `fpga`, new host opens of the disk return `EBUSY`. Selecting `host` is the operator’s confirmation that FPGA access has stopped. Switching owners synchronizes the DMA buffer on the host. Keep the guest quiescent during PCI recovery. An ordinary function reset preserves the filesystem image and ownership and replays the offset. A PCIe slot reset invalidates the hardware queue contexts. The driver blocks further queue access. Close queue files, stop the guest, unbind the function, then bind it again and repeat filesystem and queue setup. Unbinding discards the RAM-disk image. A permanently failed PCI function may need to be re-enumerated or power-cycled first.

Unbind each PF with a reserved filesystem before unloading the module. On removal the driver disables bus mastering and checks for outstanding transactions. If one function reset and a second drain check fail, it revokes the filesystem DMA mapping and keeps the backing pages pinned. It checks an unbound device again in the background and also checks on the next QDMA bind at that PCI address. If hardware stays inaccessible, the RAM can remain pinned until host reboot.

## Xilinx-VSEC (XVSEC)

Xilinx-VSEC (XVSEC) are Xilinx supported VSECs. The XVSEC Driver helps creating and deploying designs that may include the Xilinx VSEC PCIe Features.

VSEC (Vendor Specific Extended Capability) is a feature of PCIe.

The VSEC itself is implemented in the PCIe extended capability register in the FPGA hardware (as either soft or hard IP). The drivers and SW are created to interface with and use this hardware implemented feature.

The XVSEC driver currently include the MCAP VSEC, but will be expanded to include the XVC VSEC and NULL VSEC.

### Getting Started

* [XVSEC Linux Kernel Reference Driver Comprehensive documentation](https://xilinx.github.io/dma_ip_drivers/)

## AMD MDB5
 
The AMD MDB5 DMA is an integrated block for multiple DMA/bridge for PCIe v5.0,
enabling high-performance data transfer capabilities to a DMA controller.
 
This repo contains:
 
- **`client-driver`** uses the DMAEngine API and creates character
  devices for userspace access, supporting 8 read and 8 write channels
- **`client-apps`** provides userspace applications that interface with those character devices
 
The client-driver integrates with the standard Linux DMAEngine framework via the
in-kernel `dw-edma` controller, supporting 8 read and 8 write channels.
 
### Getting Started
* [MDB5 DMA Linux Driver Comprehensive Documentation](https://xilinx.github.io/dma_ip_drivers/master/MDB5/linux-kernel/software_docs/index.html)
* [Migrating from QDMA to MDB5](https://xilinx.github.io/dma_ip_drivers/master/MDB5/linux-kernel/migration_docs/toc.html)

### Support

Refer to Xilinx PCIe Forum for any queries/issues/support required w.r.t Xilinx's DMA IP Reference Drivers

Note: Issues are disabled in github for these drivers. All the queries shall be redirected through Xilinx PCIe Forum link given below.

* [Xilinx PCIe Forum](https://forums.xilinx.com/t5/PCIe-and-CPM/bd-p/PCIe)
