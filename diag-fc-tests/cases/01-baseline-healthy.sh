#!/bin/bash
# cases/01-baseline-healthy.sh - Healthy two-function adapter baseline
#
# Tests standard data collection on a normal 2-port FC adapter with:
# - Valid VPD (PN, FN, SN, EC, FC, VH, V0)
# - Driver lpfc with version
# - Valid devspec and ibm,loc-code
# - Remote ports and dm-multipath devices

fx_build_baseline
fx_check_symlinks

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "baseline healthy test" -T 2026-01-01T00:00:00Z -o -
