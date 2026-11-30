#!/bin/bash
# cases/17-missing-vpd-file.sh - VPD file does not exist in sysfs

fx_build_baseline
fx_rm devices/pci0155:90/0155:90:00.0/vpd

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing vpd" -T 2026-01-01T00:00:00Z -o -
