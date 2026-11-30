#!/bin/bash
# cases/34-vpd-declared-len-mismatch.sh - VPD-R declared length exceeds actual data length

fx_build_baseline
# VPD-R declared length = 200, but only 13 bytes of kw provided
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "$(fx_vpd_kw PN "03HD016")" 200)$(fx_vpd_end)
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd len mismatch" -T 2026-01-01T00:00:00Z -o -
