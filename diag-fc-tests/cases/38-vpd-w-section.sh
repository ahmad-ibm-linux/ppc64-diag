#!/bin/bash
# cases/38-vpd-w-section.sh - VPD contains VPD-W (tag 0x91 writeable) section

fx_build_baseline
# ID + VPD-R (PN) + VPD-W (tag 0x91, custom SN) + end
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "$(fx_vpd_kw PN "03HD016")")$(fx_vpd_section '\x91' "$(fx_vpd_kw SN "WRITEABLE_SN")")$(fx_vpd_end)
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd-w section" -T 2026-01-01T00:00:00Z -o -
