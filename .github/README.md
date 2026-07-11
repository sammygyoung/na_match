
These programs match firm names and geocodes from a `query` dataset to a list of firms in a `universe` dataset. For example, when matching union elections to Census data, the `query` data are the elections and the `universe` is the Census data. Each observation in `query` is matched to the closest firm(s) in the `universe` based on a weighted average of the firm name soft TF-IDF similarity and geographic distance.  However, many of the potential matches will be very poor matches that require a post-matching screen based on the match score and/or other criteria. 

## Required File Structure

The following file structure is required. All other directories are automatically generated. 
```
data/input/
├── query/
│   └── {qry_file}.csv          # Single file with all query observations
└── univ/
    ├── {univ_name}YYYY.csv     # One file per year (e.g., ulps_2000.csv)
    ├── {univ_name}YYYY.csv
    └── ...
code/
├── configs/
├── match_scripts/
└── 00_match_setup.R
```

File names and input variable names are set in the configuration file (`code/configs/`).

## Required Input Data Structure

Both query and universe files must be CSVs with the variables listed below. The raw
variable names do not need to match the names in this table. Instead, specify the
raw names in the configuration file with `param$qry_names` and `param$univ_names`.

| Column | Description |
|--------|-------------|
| `id` | Unique observation ID. Specify separately for query and universe files. |
| `year` | Year of the query observation. Required for query files only; universe years are inferred from the `YYYY` in each universe file name. |
| `match_name` | Firm/establishment name to match on. |
| `match_state` | Two-letter state abbreviation (e.g., `NY`, `CA`). Used to partition matching by state. |
| `match_lat` | Latitude (decimal degrees). |
| `match_lon` | Longitude (decimal degrees). |

Any additional columns in the query file are preserved and appended to the output with a `_qry` suffix.

## Running the Matching Scripts

1. Create a configuration file in `code/configs/` (see `config_cont_ulp.R` for an example). This defines input/output paths, file names, matching parameters, and the state list.
2. Run `code/00_match_setup.R`, either interactively or via command line:
   ```bash
   Rscript 00_match_setup.R match_cont_ulp
   ```
   Via the command line, the argument is the config file name without the `.R` extension. This allows you to run multiple configurations with a single bash file. 
3. Output is written to `data/output/{out_name}/matches/` as CSVs, one per state × beta × lag/lead combination.

Before any matching, a partition step reads each raw input CSV once and caches cleaned per-state-year slices under `data/output/{out_name}/intermediate/cleaned_inputs/`; all later steps read these slices instead of re-parsing the national files. Set `run_flags$partition_inputs` to 1 to delete and rebuild the slices (do this whenever the raw files, input variable names, or name-cleaning rules change) or to 0 to trust and reuse an existing nonempty slice directory.

`param$parallel_states` selects whether matching parallelizes year tasks within each state (`0`) or states with serial year tasks inside each worker (`1`). `param$keep_int_files` controls post-merge retention: `"all"`, `"weights"`, or `"none"`. The merge step logs missing annual files and combines the files that are available; cleanup runs afterward when requested.

## Matching parameters
See the config file for details on the matching parameters (e.g., year ranges, whether to parallelize, how many matches to save, etc.). 

See the tex document in references for a description of the algorithm (same as the description in the appendix of our paper. 

## Required R Packages

The matching pipeline assumes these R packages are already installed: `here`, `parallelly`, `fastmatch`, `stringr`, `stringdist`, `Matrix`, `future`, `future.apply`, `futurize`, `data.table`, and `glue`.
