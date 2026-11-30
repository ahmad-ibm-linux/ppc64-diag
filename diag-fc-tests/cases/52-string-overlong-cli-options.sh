#!/bin/bash
# cases/52-string-overlong-cli-options.sh - Over-long -r (reason) and -p arguments

fx_build_baseline
# Reason > 1024 chars (DESCR_LENGTH)
long_reason=$(printf 'R%.0s' {1..1200})

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "$long_reason" -T 2026-01-01T00:00:00Z -o -
