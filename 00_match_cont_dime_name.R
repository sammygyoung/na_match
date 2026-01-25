#######################################################################
# File that sets parameters/paths/names for the N&A matching
# Universe = DIME name files
# Query = Contract name files
#######################################################################


#######################################################################
# Preliminaries
#######################################################################
# Clear any existing data
rm(list = ls())


##### Loading packages
packages_vector <- c(
  "fastmatch", 
  "stringr",
  "stringdist", 
  "Matrix", 
  "foreach", 
  "doParallel", 
  "data.table",
  "glue"
)

# Install missing packages
new_packages <- packages_vector[
                !(packages_vector %in% installed.packages()[, "Package"])]

if (length(new_packages)) {
  install.packages(new_packages, repos = "http://cran.us.r-project.org")
}

# Load all packages
lapply(packages_vector, library, character.only = TRUE)
rm(new_packages)


#######################################################################
# Directories
#######################################################################

# Create directory list
dir <- list()

dir$rootp = "/home/sgyoung/unions"


##### Input Data Directories
dir$data = glue("{dir$rootp}/data/intermediate")

# File paths where the raw universe and query files for matching are located
dir$univ_path = glue("{dir$data}/matching_input/dime/name_match/")
dir$qry_path  = glue("{dir$data}/matching_input/contracts/")


##### Output directories
# Output name - changing the name -> new set of output directories
dir$out_name = "20250826_dime_name"

# Intermediate files
dir$out_int      = glue("/scratch/sgyoung/scratch_unions/intermediate/match_output/{dir$out_name}")
dir$weights_out  = glue("{dir$out_int}/weights")        # Directory to save the IDF and weight files
dir$soft_geo_out = glue("{dir$out_int}/name_geo_dists") # Directory to save the name and geographic distance matrices
dir$ann_matches  = glue("{dir$out_int}/ann_matches")    # Directory to save the annual top matches

# Final matches + logs
dir$out_final   = glue("{dir$data}/matching_output/{dir$out_name}")
dir$matches_out = glue("{dir$out_final}/matches")
dir$logs        = glue("{dir$out_final}/logs")


##### Programs to run
dir$prog = glue("{dir$rootp}/programs/04_matching/match_scripts")


#######################################################################
# File Names
#######################################################################

# Create file names list
file <- list()

# Input universe files
  # Files are of the form univ_nameYYYY.csv
file$univ_name = "06_dime_forMatching_"

# Input query files
  # One file stores all the query data
file$qry_file = "03_contracts_name_ForMatching"

# Names for the output files nameST_YYYY_betaBETA
file$dists         = "name_geo_dists_" # Name and geographic distance matrices for each year
file$top_match_ann = "top_matches_annual_" # Annual top matches
file$final_matches = "top_matches_all_" # All matches for a state pooled together

# File names of the different weight types
file$idf          = "idf_"
file$qry_weights  = "qry_weights_"
file$univ_weights = "univ_weights_"


#######################################################################
# Parameters for the matching program
#######################################################################

# Create parameter list
param <- list()


##### The list of states to match can be set in two ways:
  # 1. By command line arguments when running the script
  # 2. By manually setting the list of states in the script

# Get command line arguments
args <- commandArgs(trailingOnly = TRUE)

# Set state list based on command line arguments or use default
if (length(args) > 0) {

  # Use command line arguments as state list
  param$st_list <- args
  cat("\n\n", "Using states from command line:", paste(param$st_list, collapse = ", "), "\n")

} else {

  # Use manually set list of states
  param$st_list <- c("AL", "AK", "AZ", "AR", "CO", "CT", "DE", "FL", "GA", "HI", 
                "ID", "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA", "MN", 
                "MS", "MO", "MT", "NE", "NV", "NH", "NM", "NC", "ND", "OK", 
                "OR", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", 
                "WV", "WI", "WY", "CA", "NY", "PA", "OH", "IL", "NJ", "MI", "DC")

  print(glue("\n\n", "Using default state list: { paste(param$st_list, collapse = ', ')}"))

}

##### Number of leading and lagged years to include in the match 
  # i.e. c(-1, 0, 1) matches contracts with a lag, the contemporaneous period and a lead
  # WARNING: The weight_yr_st and weight_yr_end parameters need to be set to include the full range of years in the universe files implied by the lags and leads. For example, if you want to match 2000 data to five years of leading and lagged data, you need to set weight_yr_st to 1995 and weight_yr_end to 2005.
param$lags_leads <- c(-5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5)

# Years from the query file to match
param$match_yr_st  = 1983
param$match_yr_end = 2019


# Years to build the name dictionary for from the universe files
  # See the above comment about harmonizing this range with the lags and leads
param$weight_yr_st  = 1980
param$weight_yr_end = 2024


##### Using all data or just the state-specific data to generate the weights
    # State-specific weights do a better job at downweighing cities and state names
    # But sometimes there are relatively few observations in a state so the common weights 
    # might yield more precise weights
param$state_weights = 0

# Requiring two potential names to shares at least one word to be considered a match
  # Substantially reduces the number of potential matches -> faster
  # Generally doesn't find many more matches
param$common_word = 1


##### Matching parameters
    # theta = minimum JW distance between words to enter the soft TFIDF match score
    # jw_p = JW string distance (prefix) -- how much to weight the first letters of the names
    # s_min = fuzzy match score minimum. All other scores below this threshold are set to zero.
    # Note on setting s_min. You don't want it so high that you drop potential matches. So, think about the rough match threshold and set it so it's below that threshold if it's a perfect distance match. 
    # d_max = distance maximum - larger distances don't enter the weighted average
    # beta = relative weight placed on geographic distance versus string distance
    # gamma = concavity of the distance function. More concave -> punishes small differences matter more

param$theta     = .9
param$jw_p      = .1
param$s_min     = .75
param$d_max     = 100
param$beta_list = c(.2) 
param$gamma     = 1

# number of matches to save
param$n_matches = 3

# Name of the ID variable in the universe of potential matches 
param$univ_id = "match_id_fec"

# Name of the ID variable in the query dataset
param$qry_id = "match_id_cont"

# Number of cores to use for parallel processing
  # Option 1: set to 'all' to use all available cores
  # Option 2: set to a specific number of cores
    # Setting numCores to 1 will run the code sequentially -> easier to debug
param$numCores = 'all'


#######################################################################
# Running the matching code
#######################################################################


##### Debugging options

# Error Options 
# options(error = browser)
# options(error = recover)
options(error = NULL)

# Warning options
  # 0 - Print warnings at the end
  # 1 - Print warnings immediately
  # 2 - treat warnings as errors
options(warn = 1)


##### Create run flags list
run_flags <- list()

# flags for running different parts of the code
run_flags$calc_IDF      = 0
run_flags$calc_weights  = 0
run_flags$run_matches   = 0
run_flags$merge_matches = 1


##### Running the matching programs
source(glue("{dir$prog}/01_run_all.R"))
