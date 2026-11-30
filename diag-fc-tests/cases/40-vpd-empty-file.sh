#!/bin/bash
# cases/40-vpd-empty-file.sh - VPD file is 0 bytes (empty)

fx_build_baseline
fx_set_attr_raw devices/pci0155:90/0155:90:00.0/vpd ""

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd empty file" -T 2026-01-01T00:00:00Z -o -
