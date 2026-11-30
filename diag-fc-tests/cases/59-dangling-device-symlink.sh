#!/bin/bash
# cases/59-dangling-device-symlink.sh - Symlink loop or dangling device link in fc_host

fx_build_baseline
# Make host1 device symlink point to a non-existent directory
ln -sfn -- "../../non_existent_pci_dir" "$DFC_WORK/sys/devices/pci0155:90/0155:90:00.0/host1/fc_host/host1/device"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "dangling device link" -T 2026-01-01T00:00:00Z -o -
