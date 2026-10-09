#######################################################################
# Main setup file for name & address matching
# Loads configuration, sets up environment, and runs matching pipeline
# 
# Usage:
#   Rscript 00_match_setup.R [config_file_name]
#   
# Arguments:
#   config_file_name: Name of config file in code/configs/ (optional)
#   If provided, should not include the .R extension.
#######################################################################

# Clear any existing data
rm(list = ls())


#######################################################################
# Load Matching Configuration File
  # Input matching files + matching parameters
  # The name of the configuration file can be passed as a command line argument or 
  # defined directly.
#######################################################################

##### Loading here first. For the other packages, we want to set the number of threads
    # for native parallelism before loading them. But, we need here to load the config file.
library(here)


# Get config file from command line argument, or use default
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 0) {
  config_file <- paste0(args[1], ".R")
} else {
  config_file <- "config_cont_ulp.R"
}

# Construct full path and source config
config_path <- file.path(here(), "code", "configs", config_file)

# Verify config file exists
if (!file.exists(config_path)) {
  stop(paste0("Config file not found: ", config_path))
}

cat(paste0("Loading configuration from: ", config_file), "\n\n")
source(config_path)


#######################################################################
# Setup Core and Thread Counts
  # Native package thread defaults must be set before package loading.
#######################################################################

##### Loading future first so we can size the worker pool
suppressPackageStartupMessages(library(future))

##### Detecting available cores using future's availableCores()
total_cores <- as.integer(availableCores())
available_cores <- max(1L, total_cores)

##### Setting the number of future workers based on param$numCores
if (length(param$numCores) != 1L || !(param$numCores %in% c("one", "half", "all"))) {
  stop("param$numCores must be one of 'one', 'half', or 'all'.")
}

##### Validating the step-4 layout and intermediate-file retention options
  # Defaults preserve the behavior of configs that predate these parameters
if (is.null(param$parallel_states)) param$parallel_states <- 0
if (length(param$parallel_states) != 1L || !(param$parallel_states %in% c(0, 1))) {
  stop("param$parallel_states must be 0 or 1.")
}

if (is.null(param$keep_int_files)) param$keep_int_files <- "all"
if (length(param$keep_int_files) != 1L || !(param$keep_int_files %in% c("all", "none", "weights"))) {
  stop("param$keep_int_files must be one of 'all', 'none', or 'weights'.")
}

if (identical(param$numCores, "one")) {
  set_cores <- 1L
} else if (identical(param$numCores, "half")) {
  set_cores <- max(1L, floor(available_cores / 2L))
} else {
  set_cores <- available_cores
}

##### Limiting native package threads inside parallel future workers
# Half-core mode leaves capacity for two package threads per worker.
# Other parallel runs use one thread; sequential runs leave one CPU unused.
if (identical(param$numCores, "half")) {
  package_cores <- 2L
} else if (set_cores > 1L) {
  package_cores <- 1L
} else {
  package_cores <- max(1L, available_cores - 1L)
}

Sys.setenv(
  OMP_NUM_THREADS = as.character(package_cores),
  OPENBLAS_NUM_THREADS = as.character(package_cores),
  MKL_NUM_THREADS = as.character(package_cores),
  BLIS_NUM_THREADS = as.character(package_cores),
  RCPP_PARALLEL_NUM_THREADS = as.character(package_cores),
  R_DATATABLE_NUM_THREADS = as.character(package_cores)
)

options(sd_num_thread = package_cores)


#######################################################################
# Packages
#######################################################################

##### Loading packages
packages_vector <- c(
  "fastmatch",
  "stringr",
  "stringdist",
  "Matrix",
  "future",
  "future.apply",
  "futurize",
  "data.table",
  "glue"
)

# Load all packages
invisible(lapply(packages_vector, library, character.only = TRUE))

# Re-assert data.table threads after load because it applies its own defaults.
setDTthreads(package_cores)




#######################################################################
# Setup Output Directory Structure
# data/output/
# └── {out_name}/
#     ├── intermediate/                 # Intermediate processing files
#     │   ├── cleaned_inputs/           # Cleaned per-state-year input slices
#     │   ├── weights/                  # IDF and weight files
#     │   └── ann_matches/              # Annual top matches
#     ├── logs/                         # Log files from matching runs
#     └── matches/                      # Final match results
#######################################################################

# Base output directory: data/output/{out_name}/
path$out_base <- file.path(path$out, path$out_name)

# Main subdirectories under output/{out_name}/
path$out_intermediate <- file.path(path$out_base, "intermediate")
path$out_logs         <- file.path(path$out_base, "logs")
path$out_matches      <- file.path(path$out_base, "matches")

# Intermediate subdirectories (under intermediate/)
path$out_clean_inputs <- file.path(path$out_intermediate, "cleaned_inputs") # Cleaned per-state-year input slices
path$out_weights      <- file.path(path$out_intermediate, "weights")        # IDF and weight files
path$out_ann_matches  <- file.path(path$out_intermediate, "ann_matches")    # Annual top matches


##### Creating output directories if they are missing
new_dirs <- c(
  path$out_base,
  path$out_intermediate,
  path$out_logs,
  path$out_matches,
  path$out_clean_inputs,
  path$out_weights,
  path$out_ann_matches
)
lapply(new_dirs, dir.create, showWarnings = FALSE, recursive = TRUE)
rm(new_dirs)




#######################################################################
# Output File Name Patterns
#######################################################################

# Names for the output files nameST_YYYY_betaBETA
files$top_match_ann <- "top_matches_annual_" # Annual top matches
files$final_matches <- "top_matches_all_"    # All matches for a state pooled together

# File names of the cleaned input slices (sliceYYYY_ST)
files$clean_qry  <- "qry_clean_"
files$clean_univ <- "univ_clean_"

# File names of the different weight types
files$idf          <- "idf_"
files$qry_weights  <- "qry_weights_"
files$univ_weights <- "univ_weights_"




#######################################################################
# Setup Matching Scripts
#######################################################################

##### Listing the different scripts to run
prog <- list()

# Main program files
prog$run_all       <- file.path(path$prog, "00_run_all.R")
prog$partition     <- file.path(path$prog, "01_partition_inputs.R")
prog$calc_IDF      <- file.path(path$prog, "02_calc_IDF.R")
prog$calc_weights  <- file.path(path$prog, "03_calc_weights.R")
prog$coord_matches <- file.path(path$prog, "04_coord_matches.R")
prog$gen_dist      <- file.path(path$prog, "05_gen_nameAdd_dists.R")
prog$comb_geo      <- file.path(path$prog, "06_combine_geo.R")

# Supporting program files
prog$import_funcs  <- file.path(path$prog, "load_input_funcs.R")
prog$match_funcs   <- file.path(path$prog, "matching_funcs.R")
prog$helper_funcs  <- file.path(path$prog, "helper_funcs.R")

# Importing the common functions used across programs
source(prog$import_funcs)
source(prog$match_funcs)
source(prog$helper_funcs)




#######################################################################
# Setup Logging
#######################################################################

# Clear any existing sink connections before starting
while (sink.number() > 0) {
  sink()
}

log_file <- file.path(path$out_logs, glue("matching_{format(Sys.time(), '%Y%m%d_%H%M%S')}.log"))
sink(file = log_file, split = TRUE)

# Printing information to identify the configuration parameters
cat("======== MATCHING CONFIGURATION ========", "\n")
cat(glue("Running matching for states: {paste(param$st_list, collapse = ', ')}"), "\n")
cat(glue("Running matching for years: {param$match_yr_st} to {param$match_yr_end}"), "\n")
cat(glue("Running matching for leads/lags: {paste(param$lags_leads, collapse = ', ')}"), "\n")
cat(glue("Output directory: {path$out_name}"), "\n")
cat("========================================", "\n\n")




#######################################################################
# Setup Parallel Processing (future framework)
#######################################################################

# Setting up the future plan for parallelization
if (set_cores > 1L) {

  # Close any lingering parallel sessions from a previous run
  plan(sequential)

  plan(multisession, workers = set_cores)

  cat(glue("Requested cores: {set_cores}"), "\n\n")

} else {
  futurize(FALSE)
  cat("Requested cores: 1 (sequential processing, futurize disabled)\n\n")
}




#######################################################################
# Debugging Options
#######################################################################

# Error Options 
# options(error = browser)
# options(error = recover)
options(error = NULL)

# Warning options
  # 0 - Print warnings at the end
  # 1 - Print warnings immediately
  # 2 - treat warnings as errors
options(warn = 1)






#######################################################################
# Initialize Tracking Variables
#######################################################################

##### List to track the run-time of each step
t0 <- Sys.time()
step_times <- list()

##### List of variables to keep for each loop
keep_vars <- ""
keep_vars <- ls()


##### Printing the contents of the configuration in the log
cat("Configuration parameters:", "\n")
for (nm in names(param)) {
  cat(glue("{nm}: {param[[nm]]}"), "\n")
}
cat("\n")
for (nm in names(path)) {
  cat(glue("{nm}: {path[[nm]]}"), "\n")
}
cat("\n\n")




#######################################################################
# Running the Matching Programs
#######################################################################
source(prog$run_all)
