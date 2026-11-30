#!/bin/bash
# cases/56-max-remote-ports-limit.sh - Exceeding MAX_REMOTE_PORTS (32) rports

fx_build_baseline
# Add 40 remote ports to host1
for i in {2..41}; do
	fx_add_rport 1 0 $i port_id="0x01$(printf '%04x' $i)" port_name="0x500a0990$(printf '%08x' $i)"
done

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "max remote ports" -T 2026-01-01T00:00:00Z -o -
