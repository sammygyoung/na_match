#!/bin/bash
#SBATCH --time=0-4                   # Number of hours
#SBATCH -p htc                       # HTC or GENERAL
#SBATCH -q public                    # Public (no pre-emption) or private (pre-emption possible)
#SBATCH -N 1                         # Number of nodes
#SBATCH -n 1                         # Number of tasks (processes)
#SBATCH -c 12                         # CPU cores per task
#SBATCH --mem=240G                    # Total memory across processes
#SBATCH --output=/dev/null           # Suppress stdout output
#SBATCH --error=/dev/null            # Suppress stderr output
#SBATCH --mail-type=END              # Email notification at end
#SBATCH --mail-user=sgyoung@asu.edu
#SBATCH --export=NONE                # Clean environment
#SBATCH --job-name=00_match_IL_NJ_MI

# Load R module
module load r-4.4.0-gcc-12.1.0

# Define state list as a variable
# STATE_LIST="AL AK AZ AR CO CT DE FL GA HI ID IN IA KS KY LA ME MD MA MN MS MO MT NE NV NH NM NC ND OK OR RI SC SD TN TX UT VT VA WA WV WI WY CA NY PA OH IL NJ MI DC"
STATE_LIST="IL NJ MI"

# Run the R script (if STATE_LIST is empty, no arguments are passed)
STATE_LIST="${STATE_LIST:-""}"  # Use STATE_LIST if defined, otherwise empty string
Rscript 00_match_cont_dime_name.R $STATE_LIST > 00_match_IL_NJ_MI.log 2>&1