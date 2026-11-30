#!/bin/bash
# cases/10-missing-pci-device.sh - Trigger PCI address absent from sysfs
#
# Simulates invocation for an adapter that was removed / missing.
# Expected: Exit 0, partial report, stderr contains "not in sysfs" warning.

fx_build_baseline
# Remove the trigger function entirely
fx_rm devices/pci0155:90/0155:90:00.0 bus/pci/devices/0155:90:00.0

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing pci func" -T 2026-01-01T00:00:00Z -o -
