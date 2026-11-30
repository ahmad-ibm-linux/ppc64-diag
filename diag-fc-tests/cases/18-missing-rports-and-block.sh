#!/bin/bash
# cases/18-missing-rports-and-block.sh - fc_remote_ports and block directories absent

fx_build_baseline
fx_rm class/fc_remote_ports block

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing rports and block" -T 2026-01-01T00:00:00Z -o -
