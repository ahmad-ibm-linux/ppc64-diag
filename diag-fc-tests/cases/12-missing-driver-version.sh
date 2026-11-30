#!/bin/bash
# cases/12-missing-driver-version.sh - Missing module version file in /sys/module/<drv>/version

fx_build_baseline
fx_rm module/lpfc/version

run_diag_fc -p 0155:90:00.0 -t EEH_PERMANENT_FAILURE -s test -r "missing module version" -T 2026-01-01T00:00:00Z -o -
