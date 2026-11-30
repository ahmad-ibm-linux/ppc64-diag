#!/bin/bash
# cases/55-max-fc-ports-limit.sh - More than MAX_FC_PORTS (8) functions on one slot

fx_build_baseline
# Add functions .2 through .7 (total 8 functions on this slot)
for fn in {2..7}; do
	fx_add_pci_func 0155:90:00.$fn 0x0c0400
	fx_add_fc_host $((fn + 1)) 0155:90:00.$fn
done

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "max fc ports" -T 2026-01-01T00:00:00Z -o -
