# Implementation context: clean-and-partition pass + load-timer fix

Companion to `references/io_efficiency_report.md`. That report explains **why**; this file gives an implementing agent everything needed to make the changes correctly without re-exploring the repo.

**Scope — implement exactly two things:**
1. **Proposal A**: a one-time clean-and-partition pass (step 0) that reads each raw national CSV once, cleans names once, and writes per-state-year slices as **uncompressed RDS**; `clean_import_qry()`/`clean_import_univ()` become slice readers.
2. **The timer fix**: start the step-3 `load` timer before the imports in `05_gen_nameAdd_dists.R`.

**Explicitly out of scope:** Proposal B (match-ready pre-merged files), weight-dictionary format changes, by-reference/keyed merges, qs2, parquet. Do not touch `03_calc_weights.R`, `06_combine_geo.R`, or any matching-function code.

---

## 1. How the pipeline is wired (verified against current code)

- `code/00_match.sh` runs `Rscript code/00_match_setup.R $CONFIG_FILE` — one R process for the whole run.
- `code/00_match_setup.R`: sources a config from `code/configs/` (default `config_cont_ulp.R`), sets thread env vars, loads packages (`packages_vector`), builds the output tree, defines `files$*` output-name patterns and `prog$*` script paths, sources the three function files (`clean_import_funcs.R`, `matching_funcs.R`, `helper_funcs.R`), sets up logging via `sink()`, sets the `future` plan, snapshots `keep_vars <- ls()`, then `source(prog$run_all)` (line 303).
- `code/match_scripts/01_run_all.R`: four sequential blocks gated by `run_flags$calc_IDF`, `$calc_weights`, `$run_matches`, `$merge_matches`. Each block: `source()` the step script, snapshot `global_vars <- ls()` for futurize, run, then `rm(list = setdiff(ls(), keep_vars))`. Step 3 (lines 61-82) snapshots `global_vars_coord <- ls()` and loops states serially; `coord_matches(st)` (`04_coord_matches.R:101-111`) parallelizes the ~6 state-year tasks per state via `futurize`.
- Because `path`, `param`, `files`, and all sourced functions exist before `run_all` is sourced, they are inside every `ls()` snapshot and thus exported to workers. **Adding new `path$`/`files$` entries in `00_match_setup.R` requires no globals plumbing.**
- Config globals used everywhere: `path` (dirs), `files` (file-name fragments), `param` (parameters incl. `param$qry_names`/`param$univ_names` source-column maps, `param$weight_yr_st`/`weight_yr_end`), `run_flags`.
- Threading: when `param$numCores != "one"`, data.table threads are pinned to 1 in the main session and workers alike (env vars set before package load in `00_match_setup.R:77-92`). The partition pass runs in the main session and needs no special thread handling.

### Call graph for the two functions being rewritten

`clean_import_qry(state, year)` and `clean_import_univ(state, year)` live in `code/match_scripts/clean_import_funcs.R` (lines 73-123 and 127-177) and are called from exactly two places:

1. **`gen_sep_names()`** (same file, lines 183-238) — loops `param$weight_yr_st:param$weight_yr_end` calling one or both importers per year, keeps only the `cleaned_name` column. Called by:
   - Step 1: `02_calc_IDF.R::load_calc_idf(state)` with `state = "all"` (when `param$state_weights == 0`, the current production setting) or per state.
   - Step 2: `03_calc_weights.R::calc_weights(st)` twice per state (`datasets = "qry"`, then `"univ"`).
2. **Step 3: `05_gen_nameAdd_dists.R:15-16`** — one call each per task, with a concrete state and year; uses **all** columns (extra columns beyond the canonical six are collected into `additional_vars` at line 165 and carried into the match output).

So the importers must keep their exact signatures and return contracts, including `state = "all"` support (used every run by step 1). `clean_import_qry` must also keep `year = "all"` support (the partition script itself can use it; cheap to preserve).

### Current behavior contract (must be reproduced exactly)

Both importers currently: `fread(<national csv>, na.strings = ".")` → `rename_input_vars()` (renames source columns per `param$qry_names`/`param$univ_names` to `match_id`, `year`, `match_name`, `match_state`, `match_lat`, `match_lon`; for the universe, sets `year := file_year` since universe files have no year column) → filter `year == year_input` (query only, skipped when `"all"`) → filter `match_state == state` (skipped when `"all"`) → if rows remain: `cleaned_name := clean_name(match_name)` then drop rows with `is.na(cleaned_name) | cleaned_name == ""` → return. If zero rows remain after filtering, or the raw file is missing (with a `warning()`), return `data.table(cleaned_name = character(0))`.

Notes that matter for equivalence:
- Return keeps **all** columns from the raw file (renamed), plus `cleaned_name`, in raw-file row order. No keys are set.
- `clean_name()` (`helper_funcs.R:23-34`) is row-wise, so cleaning the national file once and slicing gives identical values to filtering first and cleaning after. Likewise the empty-name drop removes the same rows either way.
- Column types come from fread's inference over the **full national file** today; the partition pass also freads the full file, so slice column types are identical. (This equivalence was verified `all.equal` on realistic synthetic data for both a small and a large state — see the report.)
- `04_coord_matches.R::gen_valid_match_tasks()` (lines 30-35) checks existence of the **raw** universe CSVs to validate tasks. Leave that as-is; raw files remain the source of truth for task validation.

---

## 2. Fixed design decisions

- **Slice location:** `path$out_clean_inputs <- file.path(path$out_intermediate, "cleaned_inputs")`, i.e. `data/output/{out_name}/intermediate/cleaned_inputs/`. A new `out_name` therefore re-runs the pass (~seconds on test data; a few minutes at production scale) — acceptable, and it keeps cleaned data consistent with the config that produced it.
- **File naming** (add to the `files` list in `00_match_setup.R` next to the other patterns): `files$clean_qry <- "qry_clean_"`, `files$clean_univ <- "univ_clean_"`; slices are `{prefix}{year}_{state}.rds` (e.g. `univ_clean_2002_CA.rds`).
- **Format:** `saveRDS(..., compress = FALSE)`. Do **not** set keys on slices (that would reorder rows).
- **Empty slices are not written.** A missing slice file for a valid partition means "no data for that state-year"; the reader returns the current empty structure `data.table(cleaned_name = character(0))`. This also naturally eliminates today's wasted full reads of the query file for years it doesn't contain.
- **Manifest:** `partition_manifest.rds` in the same directory, containing: for each raw input file consumed (query file + each universe year file) its path, size, and mtime; `param$qry_names`; `param$univ_names`; the weight-year range; and `deparse(clean_name)` (so a cleaning-rule change invalidates slices). Rebuild-all-or-skip-all semantics — no partial invalidation.
- **Run-flag semantics:** `run_flags$partition_inputs == 1` means "ensure slices are current": if the manifest exists and matches, print a skip message and return; otherwise wipe the directory contents and rebuild. Safe to leave at 1 permanently. If the flag is 0 and slices are absent/stale, the importers must fail loudly (see reader spec).

---

## 3. Changes, file by file

### 3.1 New script: `code/match_scripts/00_partition_inputs.R`

Defines `partition_inputs()` (no arguments; uses the `path`/`files`/`param` globals like every other step). Logic:

1. Build the expected manifest (stat the raw files; missing raw query file → same `warning()` text pattern as today, record absence). Compare to the stored manifest with `isTRUE(all.equal(...))`; if equal and the directory exists, `cat` a "cleaned inputs up to date — skipping" message and return `invisible(NULL)`.
2. Otherwise delete existing slice files, then:
   - **Universe:** for each `yr` in `param$weight_yr_st:param$weight_yr_end` whose raw file `file.path(path$in_univ, glue("{files$univ_name}{yr}.csv"))` exists (warn and skip missing years, mirroring the current per-call warning): `fread(..., na.strings = ".")` → `rename_input_vars(match_dt, param$univ_names, ..., file_year = yr)` → `cleaned_name := clean_name(match_name)` → drop `is.na(cleaned_name) | cleaned_name == ""` → for each state present, `saveRDS` the state's rows (original order) to `{files$clean_univ}{yr}_{st}.rds`, `compress = FALSE`. Free the table (`rm()` + `gc()`) before the next year — at production scale each year is a multi-GB table.
   - **Query:** fread the single national file once → `rename_input_vars(..., param$qry_names)` (no `file_year`) → clean and drop empties the same way → save one slice per (year, state) pair actually present in the data.
3. Write the manifest last (so a crash mid-pass leaves an invalid partition, not a falsely valid one).
4. `cat` a one-line summary (files written, elapsed time).

Reuse `rename_input_vars()` and `clean_name()` — both are already sourced before `run_all` runs. Keep per-state splitting simple (`split(dt, by = "match_state")` or a loop over `unique(match_state)`); both preserve within-state row order.

### 3.2 `code/00_match_setup.R`

- Add `path$out_clean_inputs` alongside the other intermediate dirs (lines ~142-144) and include it in the `new_dirs` creation vector (lines ~148-156).
- Add `files$clean_qry` / `files$clean_univ` in the file-name-patterns section (lines ~163-175).
- Add `prog$partition <- file.path(path$prog, "00_partition_inputs.R")` with the other `prog$` entries (lines ~185-198).

### 3.3 `code/match_scripts/01_run_all.R`

Add a step-0 block before the IDF block, following the existing block pattern exactly (banner comment, `t0`/`print_step_message`, `source(prog$partition)`, call `partition_inputs()`, `rm(list = setdiff(ls(), keep_vars))`, record `step_times$Partition`). No futurize — it runs sequentially in the main session.

### 3.4 `code/match_scripts/clean_import_funcs.R`

Rewrite only the bodies of `clean_import_qry()` and `clean_import_univ()` (and the file header comment). Keep `rename_input_vars()` (the partition script uses it) and `gen_sep_names()` unchanged.

Reader spec (shared logic; a small internal helper is fine):

- Guard: if the manifest file does not exist, `stop()` with a message telling the user to run with `run_flags$partition_inputs <- 1` (this replaces silent wrong-data failure modes when the pass never ran).
- `clean_import_univ(state, year)`: keep the current `stop()` on `year == "all"`. Resolve the slice file(s): one file for a concrete state; all `{files$clean_univ}{year}_*.rds` files for `state == "all"`. `readRDS` each; multiple slices → `rbindlist(use.names = TRUE)`. Zero existing files → return `data.table(cleaned_name = character(0))`.
- `clean_import_qry(state, year)`: same pattern over `{files$clean_qry}{year}_{state}.rds`, with `year == "all"` and/or `state == "all"` expanding to all matching slice files (a `list.files(pattern=)` glob is the simple way).
- Keep the current `cat(glue("Loading query data for {state} for year {year}"))`-style progress messages.
- For `state == "all"` the row order will be grouped by state rather than raw-file order. This is consumed only by step 1/2 name-collection (`gen_sep_names` → `unique()` → IDF/weights), where content, not order, determines the saved outputs (IDF is re-sorted and keyed before saving at `02_calc_IDF.R:70-72`). Per-state-year reads — the step-3 path — preserve exact current row order. Note this in a comment.

The raw-file-missing `warning()` currently inside the importers moves to partition time; the reader treats a missing slice as legitimately empty (the manifest already told us the partition is current).

### 3.5 `code/match_scripts/05_gen_nameAdd_dists.R` (timer fix)

Move lines 36-38 (`t0 <- Sys.time()` and `match_step_times <- list()`) from inside the `if (qry_valid && univ_valid)` block to the top of the function body, **above** the `clean_import_qry`/`clean_import_univ` calls at lines 15-16. Leave `match_step_times$load <- Sys.time() - t0` (line 55) and everything downstream untouched. Result: `load` now measures imports + weight reads + merges. The timing summary print stays where it is (only reached when both datasets are valid — fine).

### 3.6 `code/configs/*.R`

Add `run_flags$partition_inputs <- 1` to the run-flags section of every config in `code/configs/` (the block mirrors `01_run_all.R`; see `config_cont_ulp.R:165-173`).

Also check `README.md` at the repo root: it documents the pipeline steps and config flags, so add a short step-0 description and the new flag where the other steps/flags are described.

---

## 4. Pitfalls checklist

- **Do not reorder rows** in slices (no `setkey`, no `setorder`). Step-3 output equivalence depends on it.
- **Do not subset columns** in slices — extra non-canonical columns must survive (step 3's `additional_vars` carries them into match output).
- **`na.strings = "."`** on every fread of raw files (current behavior; config data uses `.` for NA).
- The universe `year` column is created from the file name at partition time (`file_year` argument), exactly as today.
- `rename_input_vars()` modifies by reference and `stop()`s on missing source columns — keep calling it before any filtering so its error behavior is unchanged.
- `keep_vars`/`ls()`-snapshot hygiene: define nothing at top level in `01_run_all.R`'s new block beyond what the existing blocks do; the `rm(setdiff(ls(), keep_vars))` line cleans up `partition_inputs` after the block, same as other steps.
- The pass must handle a universe year file that is missing (warn + skip — downstream `gen_valid_match_tasks` already excludes those years from tasks).
- Memory at production scale: process one universe year at a time; `rm()` + `gc()` between years.
- Coding style: follow the repo's banner-comment conventions (`####...` section banners, `#----fn()----------` function headers with INPUT(s)/OUTPUT(s), `#####` subsection banners) and existing idioms (`data.table`, `glue`, `file.path`, snake_case).

## 5. Verification protocol

Repo test data (`data/input/`: `contracts_2002_to_2003.csv`, `ulps_2000..2005.csv`, MD-scale) runs the full pipeline in a couple of minutes sequentially.

1. **Before changing anything**, run the current code end-to-end: set `path$out_name` in `code/configs/config_cont_ulp.R` to something like `"pre_partition_check"`, all four `run_flags` = 1, `param$numCores <- "one"`, then `Rscript code/00_match_setup.R config_cont_ulp` from `code/`. (Alternatively confirm an existing recent output dir was produced by unmodified current code.)
2. Implement the changes; set `path$out_name <- "post_partition_check"` and rerun with all flags (now five) = 1.
3. **Compare outputs**: final `matches/top_matches_all_*.csv` and intermediate `ann_matches/*.rds` + `name_geo_dists/*.rds` must be identical between the two output dirs (ignore `logs/` and the new `cleaned_inputs/`). `code/testing/compare_output.R` exists for output comparison — inspect it and reuse/adapt; otherwise a small fread/readRDS + `all.equal` loop over matching file names is sufficient. Do not proceed to cleanup until this passes exactly.
4. **Idempotence**: rerun step 0 (flags on) — it must print the skip message and write nothing. `touch` a raw CSV (bump mtime) and rerun — it must rebuild.
5. **Failure mode**: with `run_flags$partition_inputs <- 0` and `cleaned_inputs/` deleted, step 3 must fail with the clear "run partition step" error, not produce empty matches.
6. **Timing sanity** in the run log: per-task `load` in the timing summary now includes imports and should be ~ms-scale on test data; `step_times` shows the new Partition step.
7. Reset `path$out_name` and any config edits to their pre-verification values before finishing (or note the intended final value for the user).

Expected performance context (from the report): on 271 MB/year synthetic national files the pass costs ~2-3 minutes once (read+clean dominates; RDS slice writes ~47s at 6 threads), and per-task imports drop from 2.9-6.5s to 0.005-0.3s. On the repo's small test data everything is sub-second; don't be alarmed that gains are invisible there — correctness is what the test data verifies.
