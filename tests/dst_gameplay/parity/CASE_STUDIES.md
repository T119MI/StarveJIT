# What the stock game comparison caught

On DST 765779, a Master could reply to every shard RPC while Caves stayed in autumn. An obstacle stopped a moving body in all three builds, yet one build delivered roughly half as many Lua callbacks. Both problems can pass tests that only check whether an operation completed.

The following observations are from Linux x86-64 dedicated servers in an offline container on macOS. Stock means the unmodified game. Upstream means StarveJIT v1.2.5 at 8f2a155. The candidate was a separate local build with runtime fixes. This test patch contains no runtime changes. The examples concern this environment and do not establish Windows client behavior.

## 1. Check replicated state after confirming connectivity

Start connected Master and Caves processes on separate copies of a disposable cluster. Observe the initial autumn, then request winter, spring, summer, autumn and winter on Master. Sample season and remaining days on each shard about two seconds after each request.

| Runtime | Master observations | Caves observations | Matching samples |
|---|---|---|---|
| Stock | autumn 20, winter 15, spring 20, summer 15, autumn 20, winter 15 | Same as Master | 6/6 |
| Upstream | Same as stock | autumn 20 at all six observations | 2/6 |
| Candidate | Same as stock | Same as Master | 6/6 |

The two upstream matches were the initial state and the return to autumn. Neither required Caves to change. Checking only the last state of an autumn-to-autumn test would have missed the problem.

In a separate isolation experiment, all 170 expected RPC replies arrived across 17 configurations, yet 11 configurations had inconsistent season samples. With a pre-fix accelerated Master and stock Caves, the problem persisted. Reversing the roles restored agreement. Disabling both JIT tiers on Master did not restore it. Disabling only `STARVEJIT_DST_NETVAR_OPT` on Master did. These interventions narrow the search to the Master's native networking path. They cannot identify a unique faulty instruction.

The candidate retained ordinary NetVar optimizations, used stock serialization and post-serialization for the `shard_network` entity and re-armed its dirty flag. Test the special case while keeping normal replication enabled.

For a quick independent check, run [the season probe](../probe_shard_seasons.lua) on Caves first, then on Master within two seconds, with both shards connected and unpaused. Use the same script path on both. This probe changes world state. Inspect the observed transitions and final season and days. It uses event notifications and a final snapshot. The table above used explicit reads on both shards at each step.

## 2. Count callbacks and the ticks that contain them

Use [the contact probe](../probe_contact_events.lua) on flat, clear terrain in a disposable world. Supply local coordinates for two parallel lanes, for example `dofile("/path/to/probe_contact_events.lua")(-80, -60, 10)` if those lanes are clear. Use the same terrain and save for all builds. Collect ten trials of 20 ticks each. The second lane excludes the obstacle through its collision mask.

| Metric | Stock | Upstream | Candidate |
|---|---:|---:|---:|
| Mean Lua callbacks per trial | 42.9 | 20.4 | 43.1 |
| Mean ticks with at least one callback | 11.0 | 11.0 | 11.0 |
| Masked-lane callbacks across ten trials | 0 | 0 | 0 |

All three builds blocked the body. Upstream delivered 52.4% fewer callbacks on average. A mod counting callbacks could see a different result. These measurements do not establish a change in damage or collision duration.

The candidate used Bullet's original narrow phase for affected pairs with Lua callbacks and retained stock server catch-up steps. The two changes were measured together. Compare repeated trials and controls before assigning a cause. Do not require an exact callback count on a single run.

## 3. Follow a sparse table into gameplay

Insert rocks into slot 1, berries into slot 4 and a carrot into slot 3. The resulting visible inventory is identical. Ask a treasure chest for the first item other than rocks. Separately invoke the worm brain's food selection and execute its EAT action.

| Observation | Stock | Upstream | Candidate |
|---|---|---|---|
| Key order | 1, 3, 4 | 1, 4, 3 | 1, 3, 4 |
| Table length | 4 | 1 | 4 |
| Chest FindItem | carrot | berries | carrot |
| Worm food consumed, five trials | carrot 5/5 | berries 5/5 | carrot 5/5 |

The candidate changed small numeric table growth. A dense inventory gave the same first eligible item in every build. Inserting the same sparse items in slot order 1, 3, 4 also gave matching worm choices. The worm test directly invoked the action selector and skipped natural pathfinding. Lua leaves sparse traversal and length underspecified. The observed item choice makes this a compatibility concern on this game build.

## 4. Use the wider survey to choose regression tests

The exploratory survey retained 190 differing outcomes in 67 review groups plus ten matching controls. These were selected after discovery. They cannot estimate a defect rate or the number of independent causes. The shard and collision tests above were separate experiments. Sparse cases 068 and 070 connect the interface survey to the item selection tests.

| Area | Differing outcomes |
|---|---:|
| Additional syntax accepted | 29 |
| Error diagnostics | 28 |
| Debug and hooks | 27 |
| Numbers and tables | 24 |
| Runtime and loading | 18 |
| Klei memory statistics | 16 |
| Strings and patterns | 14 |
| Coroutine boundaries | 12 |
| Integer argument limits | 12 |
| Source and escapes | 8 |
| Engine bindings | 2 |
| **Total** | **190** |

Examples still different in the candidate include case 026, where a fourth argument to `loadstring` changed the loaded environment, and case 044, where yielding through an index metamethod returned a value instead of failing. Cases 115 and 116 compiled on stock but were rejected upstream. These need separate triage. Extra syntax and diagnostic wording need different treatment from state replication.

The survey paired static inspection in IDA with observable Lua cases. Hashes linked the inspected files to the running binaries. An index of 169 static entries supplied leads, without proving execution of each branch. Forward and reverse batches agreed within each retained mode. All 190 differences persisted with both JIT tiers disabled. Turning off Opt 70D alone restored only the two direct tag cases. See the [nine-case pilot](README.md) for that comparison.

Against the archived stock reference, the local candidate restored seven outcomes across tag validation (001, 002), sparse tables (068, 070) and quoted control bytes (078–080). The ten controls stayed equal and 183 outcomes still differed. DataDumper emitted different bytes for an embedded NUL before the fix, although both versions could read the example back. This does not establish save corruption.

Two further stock runs of the full survey terminated abnormally after printing the batches. Both were excluded. The comparison uses the earlier stock capture with an independent post-batch response and shutdown marker. The cause of the abnormal exits is unresolved. The small pilot ran separately and all five processes exited successfully. Keep broad exploratory cases out of automatic live testing until their stability has been reviewed.

## Applying the method to a new build

Recapture stock behavior first. A change between two stock builds calls for review of the expectation. A difference between stock and the candidate on the same build calls for an isolated test. Keep the original observation, a control, the single change being tested and the result after the fix. A missing endpoint, incomplete capture or failed process leaves a case unverified. Run performance comparisons separately after checking that the workload still does the same work.
