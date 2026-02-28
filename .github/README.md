
These programs match observations from a `query` dataset to a `universe`. Each observation in the `query` is matched to the closest observations in the `universe` based on firm name similarity (soft TF-IDF) and geographic distance (Haversine). For example, when matching union elections to Census data, the `query` is the election data and the `universe` is the Census data. However, many of the potential matches will be very poor matches are require a post-matching screen based on the match score and/or other criteria. 

## Required File Structure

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

File names are set in the configuration file (`code/configs/`).

## Required Data Structure

Both query and universe CSVs must contain the following columns:

| Column | Description |
|--------|-------------|
| `{id_var}` | Unique observation ID. Variable name is set in the config via `param$qry_id` and `param$univ_id`. |
| `year` | Year of the observation. |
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

## Matching parameters
See the config file for details on the matching parameters (e.g., year ranges, whether to parallelize, how many matches to save, etc.). 


