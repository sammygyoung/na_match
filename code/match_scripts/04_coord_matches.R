#######################################################################
# Coordination file for matching process
# Generates task list, validates files, and coordinates parallel execution
#######################################################################




#######################################################################
# Generate task list for all year/lag-lead combinations
#######################################################################

#### Generate all combinations of query years and lag/lead values
match_tasks <- gen_match_tasks(param$match_yr_st, param$match_yr_end, param$lags_leads)
cat(glue("Generated {length(match_tasks$qry_yrs)} total task combinations"), "\n")




#######################################################################
# Filtering universe years outside the range and with missing files
  # This is very useful when the universe files are not available for all years 
  # E.g., if the universe files are only available every two years, this will 
  # filter out the years that do not have corresponding universe files
#######################################################################

#### Check file existence and year ranges
valid_tasks <- rep(TRUE, length(match_tasks$qry_yrs))

for (i in seq_along(match_tasks$qry_yrs)) {
  qry_yr <- match_tasks$qry_yrs[i]
  univ_yr <- match_tasks$univ_yrs[i]
  
  # Check universe year is within weight range
  if (univ_yr < param$weight_yr_st || univ_yr > param$weight_yr_end) {
    cat(glue("Out of range universe year: {univ_yr}"), "\n")
    valid_tasks[i] <- FALSE
    next
  }
  
  # Check universe file exists
  file_name <- glue("{file_list$univ_name}{univ_yr}.csv")
  univ_file_path <- file.path(path$in_univ, file_name)
  if (!file.exists(univ_file_path)) {
    cat(glue("Missing universe file for year {univ_yr}: {file_name}"), "\n")
    valid_tasks[i] <- FALSE
  }
}

# Filter to valid tasks only
match_tasks$qry_yrs <- match_tasks$qry_yrs[valid_tasks]
match_tasks$univ_yrs <- match_tasks$univ_yrs[valid_tasks]
match_tasks$labels   <- match_tasks$labels[valid_tasks]

cat(glue("After validation: {length(match_tasks$qry_yrs)} valid tasks for state {st}"), "\n")




#######################################################################
# Parallel execution over valid tasks (year/lead/lag combinations)
#######################################################################

# Variables to pass to the parallel workers
keep_vars_st <- c(keep_vars, "st", "match_tasks")

#### Process each valid task in parallel
foreach(i = seq_along(match_tasks$qry_yrs),
        .options.multicore = list(preschedule = FALSE),
        .export = keep_vars_st,
        .packages = packages_vector) %dopar% {

  qry_yr      <- match_tasks$qry_yrs[i]
  univ_yr     <- match_tasks$univ_yrs[i] 
  save_label  <- match_tasks$labels[i]
  
  # Create individual log file for this task - only separately logging when running in parallel
  if (param$numCores > 1) {
    task_log_file <- file.path(path$out_logs, glue("task_{st}_{qry_yr}{save_label}_{i}.txt"))
    sink(file = task_log_file, split = FALSE)
  }

  # Format time to show only hours and minutes
  start_time <- format(Sys.time(), "%Y-%m-%d %H:%M")
  
  cat(glue("=== TASK {i} START ==="), "\n")
  cat(glue("State: {st}"), "\n")
  cat(glue("Query Year: {qry_yr}"), "\n")
  cat(glue("Universe Year: {univ_yr}"), "\n")
  cat(glue("Label: {save_label}"), "\n")
  cat(glue("Start Time: {start_time}"), "\n")
  cat("====================", "\n\n")
  
  # Delete existing files to ensure clean processing
  soft_geo_file <- file.path(path$out_soft_geo, glue("{file_list$dists}{st}_{qry_yr}{save_label}.rds"))
  if (file.exists(soft_geo_file)) {
    unlink(soft_geo_file)
    cat(glue("Deleted existing soft_geo file: {basename(soft_geo_file)}"), "\n")
  }
  
  # Delete existing match files for all betas
  for (beta in param$beta_list) {
    beta_scale <- beta * 100
    match_file  <- file.path(path$out_ann_matches, glue("{file_list$top_match_ann}{st}_{qry_yr}_beta{beta_scale}{save_label}.rds"))
    if (file.exists(match_file)) {
      unlink(match_file)
      cat(glue("Deleted existing match file: {basename(match_file)}"), "\n")
    }
  }


  #######################################################################
  # Running the name and distance matching program
  #######################################################################
  cat("\nStarting distance calculation and matching...", "\n")
  source(prog$gen_dist, local = TRUE)
  
  end_time <- format(Sys.time(), "%Y-%m-%d %H:%M")
  cat("\n")
  cat(glue("=== TASK {i} COMPLETED ==="), "\n")
  cat(glue("End Time: {end_time}"), "\n")
  cat("========================", "\n", "\n", "\n")


  # Closing the log file when running in parallel
  if (param$numCores > 1)  sink()
}




#######################################################################
# Combine the task logs from the different parallel tasks together - if running in parallel
#######################################################################
if (param$numCores > 1) {

  ##### Combine all task logs into a single file
  combined_log_file <- file.path(path$out_logs, glue("match_{st}.txt"))
  sink(file = combined_log_file, split = FALSE)

  log_time <- format(Sys.time(), "%Y-%m-%d %H:%M")

  cat("=======================================================", "\n")
  cat(glue("COMBINED MATCHING LOG FOR STATE: {st}"), "\n")
  cat(glue("Total Tasks: {length(match_tasks$qry_yrs)}"), "\n")
  cat(glue("Log Creation Time: {log_time}"), "\n")
  cat("=======================================================", "\n\n")

  cat("DETAILED TASK LOGS:", "\n")
  cat("==================", "\n\n")

  # Append each task log to the combined file
  for (i in seq_along(match_tasks$qry_yrs)) {
    qry_yr      <- match_tasks$qry_yrs[i]
    save_label  <- match_tasks$labels[i]
    task_log_file <- file.path(path$out_logs, glue("task_{st}_{qry_yr}{save_label}_{i}.txt"))
    
    if (file.exists(task_log_file)) {
      # Read and append the individual log
      task_content <- readLines(task_log_file, warn = FALSE)
      cat(paste(task_content, collapse = "\n"))
      cat("\n\n")
      
      # Delete the individual log file
      unlink(task_log_file)
    }
  }
  sink()

  cat(glue("Completed all matching tasks for state {st}"), "\n")
  cat(glue("Combined log saved to: {combined_log_file}"), "\n")
} 