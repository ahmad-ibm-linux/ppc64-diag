#!/bin/bash
# cases/13-missing-fc-host.sh - No fc_host sysfs entry for function

fx_build_baseline
# Remove host1 directory and class symlink
fx_rm devices/pci0155:90/0155:90:00.0/host1 class/fc_host/host1

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing fc host" -T 2026-01-01T00:00:00Z -o -
