#!/bin/bash
# cases/57-max-mpath-devices-limit.sh - Exceeding MAX_MPATH_DEVICES (16) dm devices

fx_build_baseline
# Add 20 dm devices backed by this adapter
for i in {2..21}; do
	fx_add_dm $i "sd$(printf '%x' $i)" 0155:90:00.0
done

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "max mpath devs" -T 2026-01-01T00:00:00Z -o -
