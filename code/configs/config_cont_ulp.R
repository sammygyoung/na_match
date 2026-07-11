#######################################################################
# Parameters for matching the election ULPs to contract  data
    # Universe = ULPs
    # Query = Contracts
#######################################################################



#######################################################################
# Directories
  # data/
  # ├── input/
  # │   ├── query/
  # │   └── univ/
  # └── output/
  #     └── {out_name}/
  # code/
  # └── match_scripts/
#######################################################################
path <- list()
path$rootp <- here()


##### Input Data Directories
path$input <- file.path(path$rootp, "data", "input")

# File paths where the raw universe and query files for matching are located
path$in_univ <- file.path(path$input, "univ")
path$in_query  <- file.path(path$input, "query")


##### Output directories
path$out <- file.path(path$rootp, "data", "output")

# Output name - changing the name -> new set of output directories
# All subdirectories will be created under this base output directory
path$out_name <- "20260227_final"


##### Programs to run
path$prog <- file.path(path$rootp, "code", "match_scripts")




#######################################################################
# File Names
#######################################################################

# Create file names list
files <- list()

# Input universe files
  # Files are of the form univ_nameYYYY.csv
files$univ_name <- "ulps_"

# Input query files
  # One file stores all the query data
files$qry_file <- "contracts_2002_to_2003"





#######################################################################
# Parameters for the matching program
#######################################################################

# Create parameter list
param <- list()


##### State list to match
param$st_list <- list("AL", "AK", "AZ", "AR", "CO", "CT", "DE", "FL", "GA", "HI", 
            "ID", "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA", "MN", 
            "MS", "MO", "MT", "NE", "NV", "NH", "NM", "NC", "ND", "OK", 
            "OR", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", 
            "WV", "WI", "WY", "CA", "NY", "PA", "OH", "IL", "NJ", "MI", "DC")


##### Number of leading and lagged years to match on
  # i.e. c(-1, 0, 1) matches a query observation with the lagged year, the current year, and the next year. It generates a separate match file with potential matches for each of these years. 
  # WARNING: The weight_yr_st and weight_yr_end parameters need to be set to include the full range of years in the universe files implied by the lags and leads. For example, if you want to match 2000 data to five years of leading and lagged data, you need to set weight_yr_st to 1995 and weight_yr_end to 2005.
param$lags_leads <- c(-1, 0, 1)


# Years from the query file to match
param$match_yr_st  <- 2002
param$match_yr_end <- 2003


# Years to build the name dictionary for from the universe files
  # See the above comment about harmonizing this range with the lags and leads
param$weight_yr_st  <- 2000
param$weight_yr_end <- 2005


##### Using all data or just the state-specific data to generate the weights
    # State-specific weights do a better job at downweighing cities and state names
    # But sometimes there are relatively few observations in a state so the common weights 
    # might yield more precise weights
param$state_weights <- 0

# Requiring two potential names to shares at least one word to be considered a match
  # Substantially reduces the number of potential matches -> faster
  # With very large datasets, this is necessary
  # Generally doesn't find many more matches
param$common_word <- 1


##### Matching parameters
    # theta = minimum JW distance between words to enter the soft TFIDF match score
    # jw_p = JW string distance (prefix) -- how much to weight the first letters of the names
    # s_min = fuzzy name match score minimum. All other scores below this threshold are set to zero.
      # Note on setting s_min. You don't want it so high that you drop potential matches. So, think about the rough match threshold and set it so it's below that threshold if it's a perfect distance match. 
    # d_max = distance maximum - larger distances don't enter the weighted average
    # beta = relative weight placed on geographic distance versus string distance
      # You can include a list of betas and separate match files will be generated for each beta.
    # gamma = concavity of the distance function. More concave -> punishes small differences matter more
param$theta     <- .9
param$jw_p      <- .15
param$s_min     <- .75
param$d_max     <- 100
param$beta_list <- c(.3) 
param$gamma     <- .5

# number of potential matches to save
param$n_matches <- 3

##### Source variable names
  # Import scripts rename these source columns to the following standardized names:
    # match_id, year, match_name, match_state, match_lat, and match_lon
param$qry_names <- list(
  id    = "match_id_cont",
  year  = "year",
  name  = "match_name",
  state = "match_state",
  lat   = "match_lat",
  lon   = "match_lon"
)

param$univ_names <- list(
  id    = "match_id_ulp",
  name  = "match_name",
  state = "match_state",
  lat   = "match_lat",
  lon   = "match_lon"
)

# Number of cores to use for parallel processing
  # Option 1: set to "one" to run sequentially -> easier to debug
  # Option 2: set to "half" to use half of available cores
  # Option 3: set to "all" to use all available cores
param$numCores <- "one"

# Scheduling for parallel tasks
  # Passed to futurize()
  # TRUE = static scheduling (divides tasks equally at the start)
  # Inf = dynamic scheduling (tasks are assigned to workers as they finish)
  # Inf will be more efficient when (1) the individual tasks take a substantial amount of time and (2) there is variability in how large the datasets are across years (these are the different tasks). Otherwise, static scheduling has less overhead.  
param$scheduling <- TRUE

##### Step 4 parallelization layout
  # 0 = loop through states serially, parallelize the (query year x universe year) tasks within each state
  # 1 = parallelize across states; each state's tasks run serially inside its worker
    # Useful when matching two large lists for a single year (few tasks per state)
param$parallel_states <- 0

##### Intermediate file retention after a successful run
  # 'all'     = keep every intermediate file (required to rerun later with run_flags set to 0)
  # 'weights' = keep only the IDF and weight dictionaries; cleaned input slices and annual matches are deleted
  # 'none'    = delete the entire intermediate/ directory
  # Cleanup runs after the merge step completes
param$keep_int_files <- "all"



#######################################################################
# Run Flags (correspond to the blocks in 00_run_all.R)
#######################################################################
run_flags <- list()

# partition_inputs: 1 = delete and rebuild the cleaned input slices from
  # the raw files; 0 = reuse the existing slices (errors if they don't exist)
run_flags$partition_inputs <- 1
run_flags$calc_IDF      <- 1
run_flags$calc_weights  <- 1
run_flags$run_matches   <- 1
run_flags$merge_matches <- 1
