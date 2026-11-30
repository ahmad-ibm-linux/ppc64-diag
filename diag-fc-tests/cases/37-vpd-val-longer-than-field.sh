#!/bin/bash
# cases/37-vpd-val-longer-than-field.sh - VPD keyword value longer than FIELD_LEN (64)
#
# Tests truncation to FIELD_LEN-1 (63) in snprintf.

fx_build_baseline
# 100 character PN value
long_pn="1234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890"
stream=$(fx_vpd_id "TestAdapter")$(fx_vpd_r "$(fx_vpd_kw PN "$long_pn")")$(fx_vpd_end)
fx_vpd_write devices/pci0155:90/0155:90:00.0/vpd "$stream"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "vpd val long" -T 2026-01-01T00:00:00Z -o -
