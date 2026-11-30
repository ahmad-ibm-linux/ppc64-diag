#!/bin/bash
# cases/33-vpd-missing-end-tag.sh - Missing 0x78 End Tag at end of file

fx_build_baseline
# Valid ID + valid VPD-R section, but hits EOF without end tag 0x78
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "$(fx_vpd_kw PN "03HD016")")
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd missing end tag" -T 2026-01-01T00:00:00Z -o -
