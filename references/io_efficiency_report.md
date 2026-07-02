# File-IO efficiency review: na_match pipeline

**Date:** 2026-07-01
**Scope:** file IO and merges on the matching load path (steps 1-3). The match compute itself (`name_match_filter`, `geo_dist`, `soft_tfidf_dist`, `get_top_matches`) was not benchmarked or changed.
**Method:** all proposals were benchmarked on synthetic data at realistic scale (universe ≈ 3M establishments/year × 6 years, 271 MB per national CSV; CA ≈ 360k rows/year with a 495k-name weight dictionary; WY ≈ 5k rows/year, 8 query rows/year), using the pipeline's own import and weight code unmodified. Every alternative load path was checked `all.equal`-identical to the current pipeline's output before being timed. Benchmark scripts and the raw results table live in the session scratchpad (`bench/*.R`, `results/results.csv`); the numbers below are medians.

## Executive summary

The dominant inefficiency is that **every state-year task re-reads and re-cleans the full national input CSVs**. `clean_import_qry()`/`clean_import_univ()` do a full `fread` of the national file, then filter to one state-year, then run `clean_name()` — and they are called ~612 times per side per full run (once per weight-year per state in step 2, once per task in step 3). That is ~170 GB of CSV parsing per production run to deliver a few GB of data. The `match_step_times$load` timer does not even see this cost: it starts *after* the imports, at [05_gen_nameAdd_dists.R:37](../code/match_scripts/05_gen_nameAdd_dists.R#L37).

| # | Proposal | Small-state / task | CA / task | Whole run (local) | Verdict | Effort |
|---|----------|-------------------|-----------|-------------------|---------|--------|
| A | One-time clean-and-partition pass; imports read per-state-year slices | 5.78s → 0.04s | 8.4s → 1.9s | ~45-50 min saved | **High value** | Medium |
| B | Pre-merge weights into match-ready files at end of step 2 | 0.04s → 0.014s | 1.9s → 0.4-0.7s | +~4 min saved | **Medium value** (do with A) | Small |
| — | Start the `load` timer before the imports (observability fix) | — | — | — | Free, do it | Trivial |
| C | Faster weight-dict serialization alone | ~0 | 0.5s | ~4 min | Low-medium; subsumed by B | Small |
| D | By-reference weight merge | ~0 | ~0 | ~0 | **No value** — rejected | — |
| E | Hoist dict reads into futurize globals | — | — | ~0 | **No value** — rejected | — |
| F1 | Worker-local memoized loader | — | — | small | Only useful if B is rejected | Small |
| F3 | `fread(select=)` needed columns | 42% off the fread | 42% | ~half of A's read cost | Fallback only if A is rejected | Trivial |

Recommended bundle: **A + B + the timer fix**, all within the current data.table/base-R stack (uncompressed RDS; no new required dependency). Projected effect on the benchmark configuration (51 states, 6 weight years, ~306 match tasks): step-2 + step-3 IO drops from ~50 minutes of serial-equivalent wall time to under ~2.5 minutes, in exchange for a one-time ~2.5-minute partition pass per raw-data refresh. On the production SLURM cluster the savings should be larger than these local numbers (see "Network filesystem adjustment").

---

## 1. Where the time goes today

Counts per full run with 51 states, weight years 2000-2005, match years 2002-2003, lags (-1, 0, 1):

| Operation | Where | Calls/run | Measured cost per call (1 thread) |
|---|---|---|---|
| Full national query CSV fread + filter (+clean) | `clean_import_qry` ([clean_import_funcs.R:86](../code/match_scripts/clean_import_funcs.R#L86)); step 2 × 6 years × 51 states, step 3 × 306 tasks | ~612 | 0.04s (2.8 MB file; scales with file size) |
| Full universe-year CSV fread + filter (+clean) | `clean_import_univ` ([clean_import_funcs.R:147](../code/match_scripts/clean_import_funcs.R#L147)); same pattern | ~612 | 2.8s (WY) - 4.8s (CA) per call at 271 MB |
| Weight-dict `readRDS` × 2 + copy joins × 2 | [05_gen_nameAdd_dists.R:46-51](../code/match_scripts/05_gen_nameAdd_dists.R#L46-L51), once per task | ~306 | 0.02s (WY) - 1.8s (CA) |

Three structural observations:

1. **The `load` timer under-counts.** It covers only the weight-dict reads and joins; the two `clean_import_*` calls at lines 15-16 of `05_gen_nameAdd_dists.R` sit outside it. At CA scale the untimed part is ~5s/task versus ~1.8s timed. Moving `t0 <- Sys.time()` above line 15 is a free observability fix regardless of anything else.
2. **Step 2 pays the same tax.** `calc_weights(st)` triggers 12 full national freads per state via `gen_sep_names`. Measured: 18s (WY) to 45s (CA) per state at 6 threads, almost all of it redundant reading — ~21 minutes across 51 states. Two of the six query-file reads per state are for years the query file does not even contain.
3. **Production is worse than these numbers.** Under parallel runs, workers pin `data.table` to 1 thread (fread single-threaded), and the cluster filesystem adds per-open latency and lower bandwidth than local NVMe with a warm page cache.

End-to-end baseline (S0 = everything a step-3 task does before the filter/match compute):

| State | S0 today | of which untimed imports | of which timed "load" |
|---|---|---|---|
| WY (8 queries, 5k establishments) | **5.8s** | ~5.7s | ~0.03s |
| CA (1.8k queries, 360k establishments) | **8.4s** | ~6.5s | ~1.8s |

For a small state the load path is pure overhead — the actual matching takes a comparable or smaller amount of time, which is exactly the symptom that motivated this review.

## 2. Proposal A (high value): one-time clean-and-partition pass

**What changes.** Add a step 0 (new script, e.g. `code/match_scripts/00_partition_inputs.R`, plus a `run_flags$partition_inputs`): read each national CSV **once**, apply `rename_input_vars()` + `clean_name()` **once**, and write one file per state-year under `intermediate/cleaned_inputs/`. Then `clean_import_qry()`/`clean_import_univ()` become thin slice-readers (`readRDS` of the slice, or an empty table with the current warning when the slice does not exist — which also eliminates the wasted reads of query years with no data). Steps 1, 2, and 3 all consume the same slices; no other call sites change.

**Measured evidence.**

| Metric | Current | With A | 
|---|---|---|
| Per-task import, WY | 2.9s (both imports) | 0.005s (2 slice readRDS) |
| Per-task import, CA | 6.5s | 0.3s |
| End-to-end load path S0 → S3, WY | 5.78s | **0.039s** (148×) |
| End-to-end load path S0 → S3, CA | 8.44s | **1.89s** (4.5×; remainder is the gzip dict read + join, addressed by B) |
| `calc_weights` per state (step 2) | 18-45s | reads drop to ~0.01-0.6s + unchanged compute |
| Bytes parsed per run | ~170 GB of CSV | ~2.5 GB of slices |
| One-time pass cost (6 national files, 6 threads) | — | 112s read+clean + 7s (CSV slices) to 47s (RDS slices) write |

The pass pays for itself within the same run: step 1 (`calc_IDF`) alone currently spends ~112s doing the identical read+clean work, and can consume the slices instead.

**Format for the slices.** Uncompressed RDS, per-slice CSV, and hive-partitioned parquet were all timed and all reproduce the shipped import output exactly (correctness-checked). They tie at small scale (3-11ms); at CA scale parquet reads slightly fastest (0.25s vs 0.31s RDS/CSV) and is half the bytes (25 MB vs 45-52 MB), which matters on a network FS. Recommendation: **uncompressed RDS** as the default (exact type fidelity, zero new dependencies, same speed); parquet is a reasonable alternative since arrow is acceptable, but it forces partition-column restoration on read and a second format for step 3's list columns (see B), so it buys little here. Avoid `arrow::open_dataset()` + filter per task — the dataset metadata scan adds 0.1-0.3s per call versus reading the leaf file directly.

**Invalidation.** Write a small manifest (raw-file sizes + mtimes, the `param$qry_names`/`param$univ_names` mappings, and a hash of `clean_name()`'s source) next to the slices; step 0 reruns when it mismatches. This is the main implementation risk (stale slices after a raw-data refresh), and the manifest reduces it to a mechanical check.

**Risk/effort.** Medium effort: one new script, a rewrite of the two `clean_import_*` bodies, config/paths, and the manifest. Behavior-preserving by construction (the slice contents are byte-identical to the current function outputs — verified). Disk cost ~2× the raw CSVs (deletable, regenerable).

## 3. Proposal B (medium value, pairs with A): match-ready pre-merged files

**What changes.** At the end of `calc_weights(st)` ([03_calc_weights.R](../code/match_scripts/03_calc_weights.R)) — where the weight dictionaries are already in memory — join `weight_names`/`weights` onto each cleaned state-year slice and write one "match-ready" file per (side, state, year). Step 3's entire load block (lines 15-16 and 45-52 of `05_gen_nameAdd_dists.R`) collapses to two `readRDS` calls: no dictionary reads, no joins, half the file opens.

**Measured evidence** (incremental over A):

| State | A only (S3) | A + fast dicts + by-ref (S4) | B: match-ready (S5) |
|---|---|---|---|
| WY | 0.039s | 0.038s | **0.018s** (0.014s with qs2) |
| CA | 1.89s | 1.49s | **0.73s** (0.43s with qs2) |

The gzip dictionary read that B eliminates is the single largest remaining item at CA scale (1.29s per task, paid 6× per state today). B also removes ~15 lines of load/join code from the step-3 hot path and halves per-task file opens — the property that gets the network-FS bump (see below).

**Format constraint.** The list columns (`weight_names`, `weights`) disqualify `fst`, and **parquet is disqualified by measurement**: reading the CA dictionary from parquet and restoring plain R list columns took 14.0s versus 0.77s for uncompressed RDS — arrow's list-column round trip into bare R vectors is the bottleneck. Use **uncompressed RDS** (or qs2, below).

**Risk/effort.** Small: a writer loop in `calc_weights` (only for years in the match range, i.e. `match_yr_st + min(lags_leads)` through `match_yr_end + max(lags_leads)`) plus the simplified load block in `05`. Note `calc_weights` currently `rm()`s the query weights before computing universe weights, so the writer slots in per side. Rerunning step 2 becomes mandatory after a weight-relevant config change — it already is in practice.

**qs2 (optional).** qs2 read ≈ uncompressed RDS on the dictionaries (0.76 vs 0.77s CA) but is ~40% faster on the match-ready files (0.43 vs 0.73s CA) and writes 3.5× faster with gzip-sized files (23.6 MB vs 66 MB uncompressed RDS — relevant on a network FS). That is ~0.3s × ~30 large-state tasks ≈ 10s per run locally; worthwhile only if the cluster measurements show the byte count matters. Keep it as a one-line swap (`qs_save`/`qs_read` for `saveRDS`/`readRDS`), not a prerequisite.

## 4. Network filesystem adjustment (production SLURM)

All numbers above are local NVMe with a warm page cache — a lower bound on production savings for the proposals that reduce **bytes read** and **file opens**:

- Bytes: the baseline streams ~170 GB of CSV through fread per run; A+B reduce this to a few GB. On a shared cluster filesystem, bandwidth is typically the scarcer resource, so the relative gain grows.
- Opens: A+B cut per-task opens from 4 to 2 and total opens from ~2,700 to ~620. Cluster metadata operations cost 1-50ms each versus <0.1ms locally — noticeable for the small-state tasks where everything else is now sub-hundredth-second, but not the first-order term.
- The one cost that grows under A is file **count** (~700 small slice files instead of 7 large CSVs). This is well within what cluster filesystems handle comfortably, but keep slices per-state-year (hundreds), not per-anything-finer.

No bump applies to proposals that only shift CPU (D, and the CPU component of format swaps).

## 5. Rejected / low-value findings (measured, honest)

- **D — by-reference weight merge:** `univ_dt[dct, on=, ':='(...)]` timed **identical** to the shipped copy join (CA: 0.492s vs 0.495s; WY: 5ms vs 7ms). The join lookup, not the copy, is the cost. Not worth a diff on its own, and B removes the join from step 3 entirely. (Incidental finding: `setkey`ing the dictionary before the join cuts it to 0.30s; if B is adopted the key point is moot, but if only A is adopted, `setkey(dct, cleaned_name)` before saving in step 2 is a free 0.2s/task at CA scale — the key survives serialization.)
- **E — hoist dictionary reads into futurize globals:** exporting the CA dictionary to workers costs ~0.17s serialize + ~0.30s unserialize *per worker* (65 MB payload). With 16 workers that is ~5s per state versus ~8s for the 6 readRDS calls it replaces — roughly a wash, with added complexity and bigger export payloads. Superseded by B (and by F1 if B is rejected).
- **C alone — dictionary format without B:** uncompressed RDS or qs2 halves the CA dictionary read (1.29s → 0.76s), saving ~0.5s × 6 tasks per large state and ~nothing for small states. Real but minor; adopt only as part of B's format choice. **Parquet for the dictionaries is affirmatively bad** (14s CA read; see above).
- **`open_dataset()` per task:** adds 0.09-0.29s of dataset-discovery overhead per call versus reading the leaf parquet file directly. If A uses parquet, read leaves directly.
- **F3 — `fread(select=)`:** reading only the 6 pipeline columns cuts the national fread from 3.1s to 1.8s (1 thread). Worth one line **only if A is rejected**; redundant otherwise.
- **F1 — worker-local memoization:** a cached loader environment returns in ~0.1ms after the first call and survives across tasks in persistent multisession workers. Under B there is little left to memoize (each task reads its own two small files; adjacent tasks share a universe year at most). Keep in the toolbox only if B is rejected, to cut the 6× per-state dictionary reads to once per worker.

## 6. Suggested implementation order and verification

1. Timer fix in `05_gen_nameAdd_dists.R` (move `t0` above the imports) — merge any time.
2. Proposal A: step-0 partition script + manifest + slice-reader bodies for `clean_import_qry`/`clean_import_univ`.
3. Proposal B: match-ready writer at the end of `calc_weights` + collapsed load block in `05_gen_nameAdd_dists.R`.
4. Optional after cluster measurement: qs2 for the match-ready files.

Verification: the repo already has a baseline comparison harness (`code/testing/compare_output.R` against `data/testing/`); a full run on the test config must produce identical match files before/after each stage. The benchmark suite's correctness checks (slice contents and merged tables `all.equal` to the current pipeline's, WY and CA) all passed, so identical output is the expected result, not a hope.

## 7. Methodology appendix

- **Environment:** Windows 11, R 4.5.2, data.table 6-thread default (per-task benchmarks pinned to 1 thread to mirror production workers), local NVMe, warm page cache unless noted. arrow and qs2 from the user library.
- **Synthetic data:** persistent pool of 4.5M establishments (so unique names per state are realistic rather than inflated by year resampling: CA dictionary 495k rows / 22 MB gzipped, WY 7.4k rows), present per year w.p. 2/3 → ~3M rows/year; 20% of names carry punctuation, 1% accents, 2% NA; query file 30k rows over 2002-2003 with 70% of names drawn from the pool; extra non-matching columns included as in real inputs. Seed 20260701. Weight dictionaries built by running the pipeline's own `calc_IDF`/`calc_weights` on this data.
- **Timing:** medians over 3-20 iterations (fewer for multi-second ops) after 1 discarded warmup; every alternative's output checked equal to the shipped code path's output before its timing was accepted.
- **Threats to validity:** synthetic name distribution (vocabulary of 15k tokens) compresses differently than real names; warm-cache local disk (the S0 baseline measured 5.8s cold-ish vs ~2.9s from fully warmed components — real national files larger than the page cache will behave like the former); whole-run projections use a coarse 5-large / 30-medium / 16-small state bucketing anchored at the CA and WY measurements.
