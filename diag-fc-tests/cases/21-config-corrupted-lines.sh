#!/bin/bash
# cases/21-config-corrupted-lines.sh - Malformed config lines ignored with parse warnings

fx_build_baseline
sandbox_write_config "# Valid comment line
INVALID LINE WITH NO EQUALS
MPATH_ENABLED = 1
ANOTHER_BAD_LINE
"

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "corrupted config lines" -T 2026-01-01T00:00:00Z -o -
