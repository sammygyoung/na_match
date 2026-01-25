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