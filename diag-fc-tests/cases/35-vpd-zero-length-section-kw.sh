#!/bin/bash
# cases/35-vpd-zero-length-section-kw.sh - Zero length section and zero length keyword

fx_build_baseline
# VPD-R with 0-length section + another VPD-R with 0-length SN keyword
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "" 0)$(fx_vpd_r "$(fx_vpd_kw SN "" 0)")$(fx_vpd_end)
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd zero length" -T 2026-01-01T00:00:00Z -o -
