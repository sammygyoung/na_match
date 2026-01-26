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
path$out_name <- "20260125_test_match_3"


##### Programs to run
path$prog <- file.path(path$rootp, "code", "match_scripts")




#######################################################################
# File Names
#######################################################################

# Create file names list
file_list <- list()

# Input universe files
  # Files are of the form univ_nameYYYY.csv
file_list$univ_name <- "ulps_"

# Input query files
  # One file stores all the query data
file_list$qry_file <- "contracts_2002_to_2003"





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

##### Number of leading and lagged years to include in the match 
  # i.e. c(-1, 0, 1) matches contracts with a lag, the contemporaneous period and a lead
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
  # Generally doesn't find many more matches
param$common_word <- 1


##### Matching parameters
    # theta = minimum JW distance between words to enter the soft TFIDF match score
    # jw_p = JW string distance (prefix) -- how much to weight the first letters of the names
    # s_min = fuzzy match score minimum. All other scores below this threshold are set to zero.
    # Note on setting s_min. You don't want it so high that you drop potential matches. So, think about the rough match threshold and set it so it's below that threshold if it's a perfect distance match. 
    # d_max = distance maximum - larger distances don't enter the weighted average
    # beta = relative weight placed on geographic distance versus string distance
    # gamma = concavity of the distance function. More concave -> punishes small differences matter more
param$theta     <- .9
param$jw_p      <- .15
param$s_min     <- .75
param$d_max     <- 100
param$beta_list <- c(.3) 
param$gamma     <- .5

# number of matches to save
param$n_matches <- 3

# Name of the ID variable in the universe of potential matches 
param$univ_id <- "match_id_ulp"

# Name of the ID variable in the query dataset
param$qry_id <- "match_id_cont"

# Number of cores to use for parallel processing
  # Option 1: set to 'all' to use all available cores
  # Option 2: set to a specific number of cores
    # Setting numCores to 1 will run the code sequentially -> easier to debug
param$numCores <- "all"