#!/bin/bash
# cases/58-unrelated-adapter-isolation.sh - Rports and DM devices of other adapters/hosts excluded

fx_build_baseline
# Add unrelated adapter on slot 0199:80:00.0 (host9)
fx_add_pci_func 0199:80:00.0 0x0c0400
fx_add_fc_host 9 0199:80:00.0
# Add rports on host 9
fx_add_rport 9 0 0 port_id=0x090f00 port_name=0x500a0990a0000009
# Add dm device backed by host 9
fx_add_dm 9 sdz 0199:80:00.0

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "unrelated adapter iso" -T 2026-01-01T00:00:00Z -o -
