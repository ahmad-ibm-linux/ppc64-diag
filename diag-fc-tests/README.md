# diag_fc standalone test suite

Fixture-based tests for `diag_fc` (ppc64-diag `diags/diag_fc.c`). This lives
on its own orphan branch (`diag-fc-tests`) and is **not** part of the
autotools build, `make check` or the spec file. See
`diag-fc-test-suite-plan.md` for the full plan.

Status: only the scaffolding (this README) exists so far. `run_all.sh` and
`lib/` are added by later sub-tasks.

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
