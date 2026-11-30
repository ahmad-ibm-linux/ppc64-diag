#!/bin/bash
# cases/11-missing-driver-symlink.sh - Missing driver symlink in PCI function dir
#
# Finding: Missing driver link causes driver to be "unknown", which causes
# lookup of /sys/module/unknown/version, making driver_version also "unknown".
KNOWN_FINDING="FINDING-02"

fx_build_baseline
fx_rm devices/pci0155:90/0155:90:00.0/driver

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing driver link" -T 2026-01-01T00:00:00Z -o -
