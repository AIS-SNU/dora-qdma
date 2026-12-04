#!/usr/bin/env bash
set -euo pipefail

die() { echo "$*" >&2; exit 1; }
[[ $# -ge 1 && $# -le 2 ]] || die "Usage: $0 <PCI bus or BDF> [host|fpga]"
bdf=${1,,}
if [[ $bdf =~ ^[[:xdigit:]]{2}$ ]]; then
    bdf=0000:$bdf:00.0
fi
[[ $bdf =~ ^[[:xdigit:]]{4}:[[:xdigit:]]{2}:[[:xdigit:]]{2}\.[0-7]$ ]] || die "Invalid PCI address: $1"
owner=/sys/bus/pci/devices/$bdf/qdma/fs_owner
[[ -r $owner ]] || die "Filesystem ownership unavailable on $bdf; load the updated qdma-pf driver"

if (( $# == 2 )); then
    [[ $2 == host || $2 == fpga ]] || die "Owner must be host or fpga"
    (( EUID == 0 )) || die "Run with sudo to change the owner"
    printf '%s\n' "$2" > "$owner"
fi
cat "$owner"
