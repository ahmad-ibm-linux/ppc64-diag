# diag_fc standalone test suite

Fixture-based tests for `diag_fc` (ppc64-diag `diags/diag_fc.c`). This lives
on its own orphan branch (`diag-fc-tests`) and is **not** part of the
autotools build, `make check` or the spec file. See
`diag-fc-test-suite-plan.md` for the full plan.

Status: the build and sandbox harness exists (`lib/build.sh`,
`lib/sandbox.sh`, `lib/smoke.sh`), and so does the fixture builder
(`lib/fixture.sh`, `lib/fixture_selftest.sh`). `run_all.sh`, comparator and
cases are added by later sub-tasks.

## Run

```
DIAG_FC_SRC=/root/ppc64-diag ./run_all.sh [-u] [case...]
```

- `DIAG_FC_SRC`: path to a ppc64-diag checkout/working tree that contains
  `diags/diag_fc.{c,h}` and `common/{platform,utils}.{c,h}`. Default: the
  parent worktree. The suite only reads it.
- `-u`: update `expected/` files (review with `git diff`).
- `case...`: run only the named cases.
- `VALGRIND` (optional env var): wrapper command, as in `diags/test/run_tests`.

## How it works

`run_all.sh` creates a private work directory with `mktemp -d`
(`/tmp/dfc.XXXXXX`), copies the six sources into it, rewrites the hardcoded
`/sys`, `/proc` and `/etc` paths in the **copies** of `diag_fc.c` and
`platform.h` to point inside the work directory, verifies the rewrite, builds
once with plain `gcc`, and runs the binary against generated fixture trees.
The repo sources are never modified. Everything is removed on exit.

## Harness scripts (`lib/`)

All are sourceable (functions only, no side effects on source).

- `lib/build.sh`: `dfc_build_all [src]` creates `DFC_WORK`
  (`mktemp -d /tmp/dfc.XXXXXX`), copies the six sources from
  `$DIAG_FC_SRC` (default `/root/ppc64-diag`, working-tree files, never
  `git show`), rewrites `"/sys`, `"/proc`, `"/etc` string literals in the
  copies of `diag_fc.c` and `platform.h` with `sed`, verifies the rewrite
  and compiles `$DFC_WORK/diag_fc`. The verification fails the build
  (non-zero exit, message on stderr) if a `"/sys`, `"/proc`, `"/etc` or
  `"/dev` literal is left in `diag_fc.c`, `platform.c` or `platform.h`
  (the only allowed exception is the `"/tmp/diag_fc_%s.json"` output
  path), if a changed line lacks the work-dir prefix, if the files were not
  rewritten at all, or if any other copied file differs from its original.
  Warnings from `gcc` also fail the build unless `DFC_ALLOW_WARNINGS=1`.
  Run directly (`lib/build.sh [--keep]`) it builds once and cleans up.
- `lib/sandbox.sh`: `sandbox_install_cleanup_trap` (removes `DFC_WORK` on
  exit, failure, INT, TERM, HUP), `sandbox_reset` (wipe and recreate
  `sys/ proc/ etc/` and a `pSeries` `proc/cpuinfo`),
  `sandbox_write_cpuinfo [content]`, `sandbox_write_config content`,
  `run_diag_fc ARGS...` (sets `DFC_OUT`, `DFC_ERR` files and `DFC_RC`;
  honours optional `$VALGRIND`). Every function refuses to act unless
  `DFC_WORK` matches `/tmp/dfc.*`.
- `lib/fixture.sh`: fake sysfs / device-tree / VPD fixtures under
  `$DFC_WORK/sys` (no side effects on source; uses the `sandbox.sh` guard).
  Every symlink is relative; `fx_check_symlinks` enforces that and that no
  link resolves outside `$DFC_WORK`.
  - `fx_build_baseline`: healthy two-function adapter `0155:90:00.{0,1}`.
    Function .0 is `host1` (trigger), .1 is `host2`. Rports `rport-1:0-0`,
    `rport-1:0-1`, `rport-2:0-0`. `dm-0`/`dm-1` over `sdb`/`sdc` under .0.
    Driver `lpfc` 14.4.0.5, devspec `/pci@800000020000155/pci@0/fibre-channel@0`
    (`ibm,loc-code` only for .0), and valid VPD on both functions.
  - `fx_rm PATH...`, `fx_set_attr PATH VALUE`, `fx_set_attr_raw PATH FMT`
    (printf `%b`, no newline added).
  - `fx_add_pci_func BDF [CLASS] [DEVSPEC]`, `fx_add_fc_host N BDF`,
    `fx_add_rport H B I [port_id=..|port_name=..|port_state=..|roles=..]`,
    `fx_add_dm N SLAVE BDF`.
  - VPD: `fx_vpd_default BDF` (writes a valid blob), `fx_vpd_write PATH
    STREAM`, and stream builders `fx_vpd_id STR`, `fx_vpd_r CONTENT [LEN]`,
    `fx_vpd_kw KW VALUE [LEN]`, `fx_vpd_end`, `fx_vpd_section TAG CONTENT
    [LEN]`. Each builder prints a printf `%b` escape stream, so streams
    concatenate with `$(...)`. The optional `LEN` overrides the declared
    length to inject lies.
  - `fx_check_symlinks`: guard; prints OK or fails on absolute or escaping
    links.
- `lib/fixture_selftest.sh`: proves the fixture and mutators (baseline JSON
  values, each mutator's effect, VPD edge cases, guard negative tests,
  refusals). Run: `DIAG_FC_SRC=/root/ppc64-diag lib/fixture_selftest.sh`.
  Temporary asserts; later sub-tasks may fold it into cases.
- `lib/smoke.sh`: temporary end-to-end check of the two scripts above
  (platform gate, empty fake `/sys`, negative control against the real host
  `/sys`, gate-fails control, cleanup on normal exit, failure and SIGTERM).
  Run: `DIAG_FC_SRC=/root/ppc64-diag lib/smoke.sh`. The only host access is
  read-only (`ls`/`cat` under `/sys/bus/pci/devices` to pick a real address).

## Prerequisites (verified on this LPAR)

| Tool | Version / path | Needed for |
|------|----------------|------------|
| gcc | 15.3.0 (SUSE Linux), `/usr/bin/gcc` | build of the copy |
| bash | 5.2.37, `/usr/bin/bash` | runner |
| diff | GNU diffutils 3.12 | compare, rewrite check |
| sed | GNU sed 4.9 | path rewrite, masking |
| python3 | 3.13.13, `-m json.tool` | JSON validation |
| mktemp, xxd | coreutils / vim | work dir, VPD inspection |
| jq | **not installed** | not used; `python3 -m json.tool` is the validator |
| valgrind | **not installed** | optional; `$VALGRIND` hook only |

No root, mounts, `unshare`, `LD_PRELOAD`, autotools or `config.h` needed. The
binary links only against libc (`ldd`), matching `diags/Makefile.am`, which
adds no `LDADD` for `diag_fc`.

## Build flags

`diags/Makefile.am` builds `diag_fc` from `diags/diag_fc.c common/platform.c
common/utils.c` with `$(AM_CFLAGS) -Wno-stringop-truncation`. The top-level
`AM_CFLAGS` is:

```
-I common -I ela -I diags -I lpd -Wall -g -DDEBUG -DDEST_DIR='"${exec_prefix}"' -DVERSION='"@VERSION@"'
```

`CFLAGS` from the existing `config.log` is `-g -O2`. The suite mirrors that:

```
gcc -Wall -Wextra -g -O2 -DDEBUG -Wno-stringop-truncation -I<work> \
    -o <work>/diag_fc <work>/diag_fc.c <work>/platform.c <work>/utils.c
```

`-DDEST_DIR` / `-DVERSION` are omitted because none of the six sources use
them. Differences from the shipping binary (autotools flags, `-I` set) are a
documented limitation of testing a rebuilt copy.

## Safety constraint

Production-safe, data collection only. Nothing here may do or simulate a
severe event on a real host:

- No EEH injection, no driver bind/unbind, `modprobe -r`, `new_id`/`remove_id`.
- No PCI remove/rescan, bus reset (`setpci`) or `aer-inject`.
- No writes to `/sys`, `/proc` or device nodes on the real host.
- Fixture runs only open generated files under the temp work directory (the
  paths are compiled in). No root, no mounts.
- Fixture symlinks must be **relative**; an absolute `/sys/...` target would
  resolve to the real host `/sys`.

## Out of scope

`eeh_scenario_test.sh` is out of scope. It is not copied into this suite. If
it is wanted later, keep a copy in a separate repository outside ppc64-diag
and outside this suite.
