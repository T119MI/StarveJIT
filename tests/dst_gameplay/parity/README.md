# Compare outcomes across real DST runtimes

Use a small, repeatable example to separate a player-visible difference from a hypothesis about its cause. This pilot covers Linux x86-64 dedicated servers. It complements [the oracle tracer](../../../docs/oracle-tracing.md) with direct observations in regular game builds. No runtime or installer changes are required.

## From a static clue to a test

1. Identify one observable behavior, its expected inputs and a control. On build 765779 the stock tag binding checks individual arguments. The optimized dispatch in `dst/sj_dst_opt_linux.c` has a special case for an array passed as a single argument. Test a plain array, an empty table, a valid string and a table with a metatable. Call the native binding directly because the Lua wrapper can unpack arrays.
2. If using IDA to find cases, keep a private index by game build, input file SHA-256, binding, candidate source symbol and observation. For example, associate `Entity.HasAnyTag` with `sj_luna_thunk_dispatch` and the question of whether an array is accepted. Treat a changed fingerprint as a reason to rerun a case. A static match cannot establish branch coverage. Replaying the case requires no disassembler.
3. Compare the same probes on the same game build. On a game update, run stock again and compare the old and new stock observations separately. Use the new stock results to evaluate the new candidate. Record changes to reviewed expectations in the PR.
4. Isolate one variable at a time. JIT-off still uses the replacement VM and native optimizations. A toggle restoring a result implicates the affected path under these conditions. It does not establish the exact faulty instruction. If needed, pass a reduced example to `tools/oracle_run.py` to compare call traces.
5. Turn every confirmed contract into a regression test. Compare a proposed fix with both the old implementation and stock. Keep statistical observations such as sustained contacts in a separate repeated-trial suite. Measure performance in a separate run with the same workload.

## Capture

Use disposable copies of one Master save with the same mod list and scripts. Keep separate logs. Record hashes of the game, scripts, probe, VM and injector plus the Git revision, launch settings and process exit status alongside the logs. Set `STARVEJIT_REPORTS=0` and start each process with a clean environment. Use the normal Linux release paths for the accelerated runs.

| Log | Runtime | STARVEJIT_DST_JIT | STARVEJIT_MJIT | STARVEJIT_DST_OPT_LUNA_THUNK_V2 |
|---|---|---|---|---|
| stock | Unmodified DST without a preload | unset | unset | unset |
| off | Baseline StarveJIT | 0 | 0 | 1 |
| on | Baseline StarveJIT | 1 | 1 | 1 |
| toggle | Same baseline as on | 1 | 1 | 0 |
| candidate | Optional proposed fix | 1 | 1 | 1 |

After each world is ready, run the following command once using the same absolute script path in each process. The path affects error text. Shut down without saving after the end marker and check each exit status.

```lua
dofile("/path/to/tests/dst_gameplay/parity/probe.lua")
```

From this directory, compare the process output logs. Omit the last argument to assess the baseline alone.

```sh
python3 compare.py --stock stock.log --off off.log --on on.log --toggle toggle.log --candidate fixed.log
python3 test_compare.py
```

The JSON preserves success, errors, scalar types, multiple results, nil and zero results. Order is checked by running the same cases forward and backward. Exit 0 means the selected target matched stock on these cases, 1 means differences remain, and 2 means the input is unusable. The comparator checks game version, injection and JIT markers, the Luna optimization marker and batch integrity. Confirm binary identity, MJIT settings and clean shutdown independently. Matching output alone cannot establish that a case compiled.

## Demonstration on DST 765779

| Case | Stock | v1.2.5 off and on | v1.2.5 with Opt 70D disabled |
|---|---|---|---|
| HasAnyTag with one plain array | error | true | error |
| HasAllTags with one empty table | error | true | error |
| Keys inserted as 1, 4, 3 | order 1, 3, 4 and length 4 | order 1, 4, 3 and length 1 | unchanged from baseline |
| Quoted string with embedded NUL | three zero digits | one zero digit | unchanged from baseline |

The five control cases matched across all four modes. The sparse table result describes this build and insertion order. Lua does not guarantee an arbitrary sparse table's traversal order or length. This suite measures compatibility with the game's observed behavior.

## Why compare outcomes in addition to traces?

[Case studies from build 765779](CASE_STUDIES.md) show how to check replicated seasons, count collision callbacks and trace a sparse table difference to a worm eating a different item. They also give the scope and limitations of the broader 190-observation survey. The command above compares nine deterministic cases. The two live probes are separate, manual experiments.
