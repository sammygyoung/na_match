#######################################################################
# Main setup file for name & address matching
# Loads configuration, sets up environment, and runs matching pipeline
# 
# Usage:
#   Rscript 00_match_setup.R [config_file_name]
#   
# Arguments:
#   config_file_name: Name of config file in code/configs/ (optional)
#   If provided, should not include the .R extension.#######################################################################




#######################################################################
# Packages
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
  "glue",
  "here"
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
# Load Matching Configuration File
  # Input matching files + matching parameters
  # The name of the configuration file can be passed as a command line argument or 
  # defined directly. When passed as a command line argument, don't include .R. 
#######################################################################

# Get config file from command line argument, or use default
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 0) {
  config_file <- paste0(args[1], ".R")
} else {
  config_file <- "match_cont_ulp.R"
}

# Construct full path and source config
config_path <- file.path(here(), "code", "configs", config_file)

# Verify config file exists
if (!file.exists(config_path)) {
  stop(glue("Config file not found: {config_path}"))
}

cat(glue("Loading configuration from: {config_file}"), "\n\n")
source(config_path)




#######################################################################
# Setup Output Directory Structure
# data/output/
# └── {out_name}/                       
#     ├── intermediate/                 # Intermediate processing files
#     │   ├── weights/                  # IDF and weight files
#     │   ├── name_geo_dists/           # Name and geographic distance matrices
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
path$out_weights      <- file.path(path$out_intermediate, "weights")        # IDF and weight files
path$out_soft_geo     <- file.path(path$out_intermediate, "name_geo_dists") # Name and geographic distance matrices
path$out_ann_matches  <- file.path(path$out_intermediate, "ann_matches")    # Annual top matches


##### Creating output directories if they are missing
new_dirs <- c(
  path$out_base,
  path$out_intermediate,
  path$out_logs,
  path$out_matches,
  path$out_weights,
  path$out_soft_geo,
  path$out_ann_matches
)
lapply(new_dirs, dir.create, showWarnings = FALSE, recursive = TRUE)
rm(new_dirs)




#######################################################################
# Output File Name Patterns
#######################################################################

# Names for the output files nameST_YYYY_betaBETA
file_list$dists         <- "name_geo_dists_"     # Name and geographic distance matrices for each year
file_list$top_match_ann <- "top_matches_annual_" # Annual top matches
file_list$final_matches <- "top_matches_all_"    # All matches for a state pooled together

# File names of the different weight types
file_list$idf          <- "idf_"
file_list$qry_weights  <- "qry_weights_"
file_list$univ_weights <- "univ_weights_"




#######################################################################
# Setup Matching Scripts
#######################################################################

##### Listing the different scripts to run
prog <- list()

# Main program files
prog$run_all       <- file.path(path$prog, "01_run_all.R")
prog$calc_IDF      <- file.path(path$prog, "02_calc_IDF.R")
prog$calc_weights  <- file.path(path$prog, "03_calc_weights.R")
prog$coord_matches <- file.path(path$prog, "04_coord_matches.R")
prog$gen_dist      <- file.path(path$prog, "05_gen_nameAdd_dists.R")
prog$comb_geo      <- file.path(path$prog, "06_combine_geo.R")

# Supporting program files
prog$import_funcs  <- file.path(path$prog, "clean_import_funcs.R")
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
# Setup Parallel Processing
#######################################################################

# Available cores
avail_cores <- strtoi(system("nproc", intern = TRUE))
cat(glue("Available cores: {avail_cores}"), "\n")

# Setting the number of cores based on param$numCores
if (param$numCores == "all") {
  set_cores <- avail_cores
} else {
  set_cores <- param$numCores
}

# Running the code in parallel if more than one core is requested
if (set_cores > 1) {

  # Stopping when the requested number of cores exceeds available cores
  if (set_cores > avail_cores) {
    stop(glue("Requested {set_cores} cores, but only {avail_cores} are available."), "\n")
  }

  # Creating a cluster with the requested number of cores
  cl <- makeCluster(set_cores)
  registerDoParallel(cl)
  cat(glue("Requested cores: {set_cores}"), "\n\n")

} else {
  registerDoSEQ()
  cl <- NULL  # No cluster needed
  cat("Requested cores: 1 (sequential processing)\n\n")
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
# Run Flags
#######################################################################

run_flags <- list()

# Flags for running different parts of the code
run_flags$calc_IDF      <- 1
run_flags$calc_weights  <- 1
run_flags$run_matches   <- 1
run_flags$merge_matches <- 1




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
