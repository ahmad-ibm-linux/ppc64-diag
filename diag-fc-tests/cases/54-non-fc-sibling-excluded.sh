#!/bin/bash
# cases/54-non-fc-sibling-excluded.sh - Non-FC function on same slot (class not 0x0c04xx) must be excluded

fx_build_baseline
# Add function .2 with Ethernet class 0x020000 on the same slot
fx_add_pci_func 0155:90:00.2 0x020000

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "non fc sibling" -T 2026-01-01T00:00:00Z -o -
