# Project Overview
R code for a matching algorithm based on firm names and geocoordinates. It includes the code, testing data, and reference documents that describe the algorithm. 

# Repo Structure
- `code/`: R code for the matching algorithm
  - `configs/`: configuration files for one run of the match. 
  - `match_scripts/': R scripts to implement the match.
  - `00_match_setup.R`: R script that runs the match for a given configuration file.
  - `00_match.sh`: example bash script for running the matching algorithm on a cluster.
  - `testing/`: directory with a script `compare_output.R` that compares the output of a new run to the output to the saved matches from the January 2026 run. 
- `data/`: input and output data for matching
  - `input/`: input data for the matching algorithm separated based on the `query` and `univ` (universe) datasets. 
  - `output/`: output data from the matching algorithm. The output is separated based on the name in the configuration file. 
  - `testing/`: saved data from the January 2026 run to compare to new runs.
- `references/`: reference documents describing the matching algorithm.

# Instructions
- To run the matching algorithm, run the `00_match_setup.R` script.
- After changing the code, run the `compare_output.R` script to compare the output of the new run to the saved matches from the January 2026 run.