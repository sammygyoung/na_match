#######################################################################
# Step 1: Partitioning the raw inputs into cleaned state-year slices
#######################################################################
if (run_flags$partition_inputs == 1) {
  t0 <- Sys.time()
  print_step_message("Starting Input Partitioning", t0)

  source(prog$partition)

  # Clearing the existing slices
  unlink(list.files(path$out_clean_inputs, full.names = TRUE))

  # Dispatch one partition task: "qry" -> the query file, otherwise a universe year
  partition_task <- function(task) {
    if (identical(task, "qry")) partition_qry() else partition_univ_year(task)
  }

  # Parameters to pass to futurize
  global_vars <- ls()

  # One parallel task per raw input file (each universe year + the query file)
  lapply(c(as.list(param$weight_yr_st:param$weight_yr_end), "qry"), partition_task) |>
    futurize(scheduling = param$scheduling,
             globals = global_vars,
             packages = packages_vector)

  cat(glue("Partition pass complete: {length(list.files(path$out_clean_inputs))} slices written"), "\n")

  # Removing all variables except those defined in the shell file
  rm(list = setdiff(ls(), keep_vars))

  step_times$Partition <- Sys.time() - t0
}




#######################################################################
# Step 2: Calculating the IDF
#######################################################################
if (run_flags$calc_IDF == 1) {
  t0 <- Sys.time()
  print_step_message("Starting IDF Calculation", t0)

  source(prog$calc_IDF)

  # Parameters to pass to futurize
  global_vars <- ls()

  # Calculating state-specific IDF or overall IDF
  if (param$state_weights == 1) {
    lapply(param$st_list, calc_IDF) |>
      futurize(scheduling = param$scheduling,
               globals = global_vars,
               packages = packages_vector)
  } else {
    calc_IDF("all")
  }

  # Removing all variables except those defined in the shell file
  rm(list = setdiff(ls(), keep_vars))

  step_times$IDF <- Sys.time() - t0
}




#######################################################################
# Step 3: Calculating the name weights separately for each state
#######################################################################
if (run_flags$calc_weights == 1) {
  t0 <- Sys.time()
  print_step_message("Starting Weight Calculation", t0)

  source(prog$calc_weights)

  # Parameters to pass to futurize
  global_vars <- ls()

  lapply(param$st_list, calc_weights) |>
    futurize(scheduling = param$scheduling,
             globals = global_vars,
             packages = packages_vector)

  # Removing all variables except those defined in the shell file
  rm(list = setdiff(ls(), keep_vars))

  step_times$Weights <- Sys.time() - t0
}




#######################################################################
# Step 4: Coordinated matching for each state
#######################################################################
if (run_flags$run_matches == 1) {
  t0 <- Sys.time()

  source(prog$gen_dist)
  source(prog$coord_matches)

  # Separate global variables to keep inside the below loop for futurize()
  global_vars_coord <- ls()

  # Looping through each state + parallelizing all the separate combinations within state
  for (st in param$st_list) {
    print_step_message(glue("Matching state: {st}"))

    # Run the coordinated matching for this state
    coord_matches(st)
  }

  # Removing all variables except those defined in the shell file
  rm(list = setdiff(ls(), keep_vars))

  step_times$Matches <- Sys.time() - t0
}




#######################################################################
# Step 5: Merging together the annual matches for each state
#######################################################################
if (run_flags$merge_matches == 1) {
  t0 <- Sys.time()
  print_step_message("Starting Overall Match Merges", t0)

  source(prog$comb_geo)

  # Parameters to pass to futurize
  global_vars <- ls()

  lapply(param$st_list, combine_geo) |>
    futurize(scheduling = param$scheduling,
             globals = global_vars,
             packages = packages_vector)

  # Removing all variables except those defined in the shell file
  rm(list = setdiff(ls(), keep_vars))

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