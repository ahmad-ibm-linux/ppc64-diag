#!/bin/bash
# cases/15-invalid-devspec-prefix.sh - Devspec does not start with '/'

fx_build_baseline
fx_set_attr devices/pci0155:90/0155:90:00.0/devspec "pci@800000020000155/no-slash"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "invalid devspec" -T 2026-01-01T00:00:00Z -o -
