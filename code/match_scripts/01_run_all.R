#######################################################################
# Step 0: Preliminaries
#######################################################################


##### Creating output directories if they are missing
new_dirs <- c(
  dir$out_base,
  dir$out_intermediate,
  dir$out_logs,
  dir$out_matches,
  dir$out_weights,
  dir$out_soft_geo,
  dir$out_ann_matches
)
lapply(new_dirs, dir.create, showWarnings = FALSE, recursive = TRUE)
rm(new_dirs)


##### Listing the different scripts to run
prog <- list()

# Main program files
prog$run_all       <- file.path(dir$prog, "01_run_all.R")
prog$calc_IDF      <- file.path(dir$prog, "02_calc_IDF.R")
prog$calc_weights  <- file.path(dir$prog, "03_calc_weights.R")
prog$coord_matches <- file.path(dir$prog, "04_coord_matches.R")
prog$gen_dist      <- file.path(dir$prog, "05_gen_nameAdd_dists.R")
prog$comb_geo      <- file.path(dir$prog, "06_combine_geo.R")

# Supporting program files
prog$import_funcs  <- file.path(dir$prog, "clean_import_funcs.R")
prog$match_funcs   <- file.path(dir$prog, "matching_funcs.R")
prog$helper_funcs  <- file.path(dir$prog, "helper_funcs.R")

# Importing the common functions used across programs
source(prog$import_funcs)
source(prog$match_funcs)
source(prog$helper_funcs)




##### Generating a log file for all steps except the matching (we create separate state-specific logs for this step)

# Clear any existing sink connections before starting
while (sink.number() > 0) {
  sink()
}

log_file <- file.path(dir$out_logs, glue("01_run_all_{format(Sys.time(), '%Y%m%d_%H%M%S')}.log"))
sink(file = log_file, split = TRUE)

# Printing information to identify the shell-file parameters
cat("----------------------------", "\n")
cat(glue("Running matching for states: {paste(param$st_list, collapse = ', ')}"), "\n")
cat(glue("Running matching for years: {param$match_yr_st} to {param$match_yr_end}"), "\n")
cat(glue("Running matching for leads/lags: {paste(param$lags_leads, collapse = ', ')}"), "\n")
cat("----------------------------", "\n\n")


##### Number of cores for the parallel package

# Available cores
avail_cores = strtoi(system("nproc", intern = TRUE))
cat(glue("Available cores: {avail_cores}"), "\n")

# Setting the number of cores based on param$numCores
if (param$numCores == "all") {
  set_cores = avail_cores
} else {
  set_cores = param$numCores
}

# Running the code in parallel if more than one core is requested
if (set_cores > 1) {

  # Stopping when the requested number of cores exceeds available cores
  if (set_cores > avail_cores) {
    stop(glue("Requested {set_cores} cores, but only {avail_cores} are available."), "\n")
  }

  # Creating a cluster with the requested number of cores
  cl = makeCluster(set_cores)
  registerDoParallel(cl)
  cat(glue("Requested cores: {set_cores}"), "\n\n")

} else {
  registerDoSEQ()
  cl = NULL  # No cluster needed
  cat("Requested cores: 1 (sequential processing)\n\n")
}




##### List to track the run-time of each step
    # Defining above keep_vars so they aren't removed
    # This value of t0 is overwritten, but it gets saved in keep_vars
t0 <- Sys.time()
step_times <- list()

##### List of variables to keep for each loop
    # Defining after loading the common functions -> keeps these functions 
keep_vars = ""
keep_vars = ls()


##### Printing the contents of the shell file in the log
cat("Shell file parameters:", "\n")
for (nm in names(param)) {
  cat(glue("{nm}: {param[[nm]]}"), "\n")
}
cat("\n")
for (nm in names(dir)) {
  cat(glue("{nm}: {dir[[nm]]}"), "\n")
}





#######################################################################
# Step 1: Calculating the IDF
# Outside a state loop because we have the option of calculating the IDF for all states at once
#######################################################################
if (run_flags$calc_IDF == 1) {
  t0 <- Sys.time()
  print_step_message("Starting IDF Calculation", t0)

  source(prog$calc_IDF)

  # Removing all variables except those defined in the shell file
  rm(list = setdiff(ls(), keep_vars))

  step_times$IDF <- Sys.time() - t0
}




#######################################################################
# Step 2: Calculating the name weights separately for each state
#######################################################################
if (run_flags$calc_weights == 1) {
  t0 <- Sys.time()
  print_step_message("Starting Weight Calculation", t0)

  foreach(st = param$st_list,
           .options.multicore = list(preschedule = FALSE),
           .export = keep_vars,
           .packages = packages_vector) %dopar% {    

    source(prog$calc_weights, local = TRUE)

    # Removing all variables except those defined in the shell file
    rm(list = setdiff(ls(), keep_vars))
  }

  step_times$Weights <- Sys.time() - t0
}




#######################################################################
# Step 3: Coordinated matching for each state
#######################################################################
if (run_flags$run_matches == 1) {
  t0 <- Sys.time()

  for (st in param$st_list) {
    print_step_message(glue("Matching state: {st}"))

    # Redefining the keep variables to include the state
    keep_vars_st = c(keep_vars, "st")

    # Run the coordinated matching for this state
    source(prog$coord_matches, local = TRUE)

    # Removing all variables except those defined in the shell file
    rm(list = setdiff(ls(), keep_vars))
  }

  step_times$Matches <- Sys.time() - t0
}




#######################################################################
# Step 4: Merging together the annual matches for each state
#######################################################################
if (run_flags$merge_matches == 1) {
    t0 <- Sys.time()
  print_step_message("Starting Overall Match Merges", t0)

  foreach(st = param$st_list,
           .options.multicore = list(preschedule = FALSE),
           .export = keep_vars,
           .packages = packages_vector) %dopar% {

    source(prog$comb_geo, local = TRUE)

    # Removing all variables except those defined in the shell file
    rm(list = setdiff(ls(), keep_vars))
  }


  step_times$Merge <- Sys.time() - t0
}





#######################################################################
# Run-time summary
#######################################################################
cat("\n======== TIMING SUMMARY ========\n")
for (nm in names(step_times)) {
  secs <- as.numeric(step_times[[nm]], units = "secs")
  cat(sprintf("%-8s : %6.1f sec\n", nm, secs))
}
cat("================================\n")

# Closing the log file
sink()