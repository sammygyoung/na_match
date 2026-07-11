# na_match pipeline: agent context file

**Written:** 2026-07-02 and updated 2026-07-11 on branch `faster_io`. Purpose: let an agent modify this pipeline without re-exploring the repo. Trust this file for the current pipeline structure.

## 1. What the pipeline does

Matches firm names + geocodes from a **query** dataset (one national CSV, e.g. contracts) to a **universe** dataset (one national CSV per year, e.g. ULPs), state by state, using soft TF-IDF name similarity blended with geographic distance. Output: per-state CSVs of the top `param$n_matches` candidate matches per query record.

## 2. How a run works

- Entry: `Rscript code/00_match_setup.R <config_name>` (config name without `.R`; default `config_cont_ulp`). One R process for the whole run. On the production cluster this is wrapped by `code/00_match.sh` (SLURM).
- `code/00_match_setup.R`: sources the config from `code/configs/` → sets thread env vars **before** loading packages → loads packages (`packages_vector`) → builds the output tree → defines `files$*` name patterns and `prog$*` script paths → sources the three shared function files → starts `sink()` logging to `logs/` → sets the future plan → snapshots `keep_vars <- ls()` → `source(prog$run_all)`.
- `code/match_scripts/00_run_all.R`: five sequential blocks plus optional cleanup, gated by `run_flags$*` and `param$keep_int_files`:
  | Step | Flag | Script sourced | What it does |
  |---|---|---|---|
  | 1 Partition | `partition_inputs` | `01_partition_inputs.R` | Wipe + rebuild cleaned per-state-year slices from raw CSVs |
  | 2 IDF | `calc_IDF` | `02_calc_IDF.R` | Word IDF over all names (`state_weights==0` → one `"all"` call) |
  | 3 Weights | `calc_weights` | `03_calc_weights.R` | Per-state weight dictionaries (qry + univ), futurized over states |
  | 4 Matching | `run_matches` | `04_coord_matches.R` + `05_gen_nameAdd_dists.R` | Serial loop over states; ~6 (qry_yr, univ_yr) tasks per state futurized |
  | 5 Merge | `merge_matches` | `06_combine_geo.R` | rbind annual match files → final per-state CSVs, futurized over states |
- Each block follows the same pattern: banner, `t0`/`print_step_message`, `source(prog$<step>)`, `global_vars <- ls()`, the futurized `lapply`, `rm(list = setdiff(ls(), keep_vars))`, `step_times$<Name>`.
- **Globals mechanics (important):** `futurize(globals = global_vars, packages = packages_vector)` exports by name. Anything a worker needs must exist **before** the `global_vars <- ls()` snapshot. Step 4 snapshots `global_vars_coord`; `param$parallel_states = 0` parallelizes year tasks within a serial state loop, while `1` parallelizes states and runs each state's year tasks explicitly serially inside its worker.
- **Threading:** `param$numCores` ∈ "one"/"half"/"all". When parallel, data.table/BLAS threads are pinned to 1 in the main session *and* workers (env vars set before package load); when sequential (`"one"`), `futurize(FALSE)` disables parallelism entirely and the main session gets `availableCores()-1` data.table threads. So per-fread parallelism exists only in sequential runs; parallel runs get concurrency across futurize tasks.

## 3. Data flow and file inventory

Raw inputs (`data/input/`): `query/{files$qry_file}.csv` (has a year column), `univ/{files$univ_name}{YYYY}.csv` (year comes from the file name). All raw freads use `na.strings = "."`. `param$qry_names`/`param$univ_names` map source column names to the canonical six: `match_id, year, match_name, match_state, match_lat, match_lon` (via `rename_input_vars()`, which stops on missing columns). Extra query columns are preserved end-to-end (step 4 collects them as `additional_vars` into the output).

Output tree `data/output/{path$out_name}/`:

| Location | Files | Written by | Read by |
|---|---|---|---|
| `intermediate/cleaned_inputs/` | `qry_clean_{yr}_{ST}.rds`, `univ_clean_{yr}_{ST}.rds` (uncompressed RDS) | step 1 | steps 2, 3, 4 via `load_qry_slice()`/`load_univ_slice()` |
| `intermediate/weights/` | `idf_all.rds` (or per state), `qry_weights_{ST}.rds`, `univ_weights_{ST}.rds` | steps 2, 3 | step 3 reads IDF; step 4 reads the two weight dicts per task |
| `intermediate/ann_matches/` | `top_matches_annual_{ST}_{qryyr}_beta{B}{label}.rds` | step 4 | step 5 |
| `matches/` | `top_matches_all_{ST}_beta{B}{label}.csv` (fwrite, `na=""`, `logical01=TRUE`) | step 5 | final output |
| `logs/` | `matching_{timestamp}.log` (sink, split=TRUE) | setup | — |

Labels: `{label}` is `_L{n}`/`_F{n}` per lag/lead (`get_save_label()` in `helper_funcs.R`); tasks come from `gen_match_tasks()` = match years × `param$lags_leads`, validated by `gen_valid_match_tasks()` (`04_coord_matches.R`), which checks the **raw** universe CSV exists (raw files stay the source of truth for task validity, not slices).

## 4. Key contracts and invariants (byte-identical output depends on these)

- **Slices preserve raw-file row order** (no `setkey`/`setorder`), keep **all** columns + `cleaned_name`, and drop rows with empty/NA cleaned names. Empty state-years are represented by **absence of the slice file**; readers return `data.table(cleaned_name = character(0))` for missing slices.
- **Flag semantics:** `run_flags$partition_inputs = 1` deletes and rebuilds all slices. `0` trusts and reuses the existing slices, stopping only when the cleaned-input directory is empty. The operator must rebuild after raw-input or cleaning-rule changes and must not reuse an incomplete partition.
- **Merge and cleanup semantics:** the merge step logs missing annual files and combines the files that exist. If retention is `"weights"` or `"none"`, cleanup runs after that merge step without verifying deletion. The operator must not request cleanup for an incomplete match run.
- Column types come from fread over the full national file (slices inherit them), matching the pre-partition behavior exactly.
- `load_*_slice(state="all", ...)` returns rows grouped by slice file (alphabetical), not raw order — safe because only steps 2/3 use `"all"` and they reduce through `unique()`; the IDF is re-sorted and keyed before saving. Per-state-year reads (step 4) preserve exact raw order.
- **Tie-breaking:** `get_top_matches()` sorts by descending total score, ascending universe ID, and ascending universe name. Input IDs are checked for missing values and duplicates before slices are written, so the result is independent of raw universe row order.
- The step-4 `load` timer starts at the top of `gen_nameAdd_dists()`, before the slice loads (it covers imports + weight reads + merges).

## 5. Function/file inventory (post-refactor names)

- `code/match_scripts/01_partition_inputs.R`: `write_state_year_slices()` (clean + split + save; `split(by=c("year","match_state"))` preserves within-group order), `partition_univ_year(yr)`, `partition_qry()`. The parallel dispatch (`partition_task()`) and directory wipe live **inline in the step-1 block of `00_run_all.R`**, defined before that block's `global_vars <- ls()` so futurize exports it.
- `code/match_scripts/load_input_funcs.R`: `rename_input_vars()` (by-reference; `dataset_label` arg feeds its missing-column error — deliberate, do not remove), `read_clean_slices()` (guard + glob for `"all"`), `load_qry_slice(state, year)`, `load_univ_slice(state, year)` (stops on `year=="all"`), `gen_sep_names()` (collects unique cleaned names across weight years for steps 2/3).
- `code/match_scripts/matching_funcs.R`: `name_match_filter()`, `geo_dist()`, `soft_tfidf_dist()`, `get_top_matches()` — the compute core; never touched during the IO work.
- `code/match_scripts/helper_funcs.R`: `print_step_message()`, `clean_name()`, `get_save_label()`, `gen_match_tasks()`.
- `05_gen_nameAdd_dists.R`: `gen_nameAdd_dists(st, qry_yr, univ_yr, save_label)` — loads two slices, merges weight dictionaries, computes filter → geographic distance → soft TF-IDF → per-beta `get_top_matches`, saves annual matches, and prints a per-task timing summary. Score matrices are no longer serialized because no downstream step reads them.
- `04_coord_matches.R`: `coord_matches(st, parallel_tasks)` either futurizes a state's valid tasks or runs them explicitly serially inside an across-state worker; `run_match_task` deletes pre-existing task outputs before running.

## 6. Testing regime (use this for any behavior-affecting change)

The repo's test data (`data/input/`, MD-scale: 51 matching states, years 2000–2005, query 2002–2003) runs the full pipeline in roughly 5–8 minutes sequentially and 2–4 minutes in parallel on the development machine. Expected default artifacts are **438 slices**, 103 weight RDS files, 306 annual-match RDS files, and 153 final CSVs.

1. For surgical control-flow or cleanup changes that do not alter matching calculations, run a WY/MD smoke comparison with query year 2002, lag/lead 0, weight years 2000–2005, and one core. Generate a fresh pre-change baseline and require exact equality of all five weight files, two annual files, and two final CSVs.
2. Also copy the candidate run and test `partition_inputs = 0`, then run a merge-only `keep_int_files = "weights"` copy. Require exact outputs and the documented retention layout.
3. Parse every edited R file, run `git diff --check`, search for removed dependencies, and inspect logs. The July 2026 smoke runs completed in 2.9–13.3 seconds each.
4. For changes to matching formulas, ranking, data transformations, or parallel execution semantics, run a complete fixture comparison against a fresh baseline from the version being replaced.
5. The committed reference `data/testing/20260125_matches` **predates the current name cleaner** (commit 8f2def3) — do not use it as the faster-IO baseline.

## 7. Hard-won practical gotchas (dev machine: Windows 11, Dropbox-synced repo)

- **Never edit any `.R` file while a pipeline run is executing.** R reads the top-level script *and* each step script from disk incrementally mid-run (step scripts are `source()`d when their block starts). Editing shifts byte offsets and causes bogus parse errors or, worse, executes half-edited code. Files already sourced into memory (setup, config, the three function files) are safe *after* setup completes, but the safe rule is: finish all edits, then run.
- **Dropbox holds file locks.** `Remove-Item -Recurse` on output dirs often fails on the first try ("being used by another process") and succeeds seconds later — just retry; don't escalate.
- The user's `.Rprofile` prints two benign `rm(is_arf, vsc_init)` warnings on every Rscript invocation — ignore them.
- lintr/IDE diagnostics on this repo (indentation, `no visible binding` for data.table NSE, 80-char lines) are pre-existing repo-wide style noise — do not "fix" them.
- The `git fetch`/push path to `git@github.com:sammygyoung/na_match.git` (SSH) can hang from agent shells (~2 min timeout observed). Local commits are unaffected. Use the `econ-git` skill for commit/push requests; it stages everything (`git add -A`).
- `data/` (except test reference dirs), `code/testing/`, and `code/validation/` are gitignored; `references/` is tracked.
- Parse-check edited R files cheaply with `Rscript -e "parse('file')"` before running the pipeline.
- Config toggling for tests: PowerShell `-replace`/`Set-Content` works but occasionally hits the Dropbox lock and leaves the file unchanged — **verify the flag actually flipped** (`Select-String`) before trusting a test result.

## 8. Production context

Production runs on a SLURM cluster (network filesystem; ~60 GB/CPU available — memory is generally not the binding constraint, wall time and file IO are). Numbers measured locally understate cluster gains for changes that cut bytes read or file opens. `arrow` is an acceptable dependency; `qs2` is installed locally; but the pipeline currently needs neither (uncompressed RDS everywhere). Parquet was measured **bad** for the list-column weight dictionaries. Pre-merging weights into match-ready files at the end of step 3, which would collapse step 4's load block, was deliberately deferred and remains unimplemented.

## 9. Current state / likely next work

The current pipeline includes CSV preprocessing into reusable state-year slices, deterministic tie-breaking, across-state parallelism, and configurable intermediate-file retention. Partition reuse and merging deliberately trust correct operator use. A complete repository-fixture comparison and a post-simplification WY/MD smoke comparison found no unexplained match changes; production-data cluster signoff remains separate.
