#!/bin/bash
#SBATCH --time=0-3                   # Number of hours
#SBATCH -p htc                       # HTC or PUBLIC
#SBATCH -q public                    # Public (no pre-emption) or private (pre-emption possible)
#SBATCH -N 1                         # Number of nodes
#SBATCH -n 1                         # Number of tasks (processes)
#SBATCH -c 16                         # CPU cores per task
#SBATCH --mem=48G                    # Total memory across processes
#SBATCH --output=/dev/null           # Suppress stdout output
#SBATCH --error=/dev/null            # Suppress stderr output
#SBATCH --mail-type=END              # Email notification at end
#SBATCH --mail-user=sgyoung@asu.edu
#SBATCH --export=NONE                # Clean environment
#SBATCH --job-name=00_match_cont_ulp

# Usage: sbatch 00_match_cont_ulp.sh [config_file]
#   config_file: Name of config file in code/configs/ (without .R extension)
#                Default: config_cont_ulp

# Load R module
module load r-4.4.0-gcc-12.1.0

# Get config file from argument or use default
CONFIG_FILE="${1:-config_cont_ulp}"

# Run the R script with config file as argument
Rscript 00_match_setup.R $CONFIG_FILE > 00_match_cont_ulp.log 2>&1
