#!/bin/bash
# cases/14-missing-devspec.sh - Missing devspec file

fx_build_baseline
fx_rm devices/pci0155:90/0155:90:00.0/devspec

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing devspec" -T 2026-01-01T00:00:00Z -o -
