#!/bin/bash
# cases/20-config-mpath-disabled.sh - MPATH_ENABLED=0 in diag_fc.config

fx_build_baseline
sandbox_write_config "MPATH_ENABLED = 0
MAX_REPORT_SIZE_KB = 4096"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "mpath disabled config" -T 2026-01-01T00:00:00Z -o -
