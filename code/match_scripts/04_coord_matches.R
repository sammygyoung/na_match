#######################################################################
# Coordination file for matching process
# Generates task list, validates files, and executes each matching task in parallel
#######################################################################


#######################################################################
# gen_valid_match_tasks(): Generate and validate task list
  # Generates all year/lag-lead combinations, then filters out tasks
  # where the universe year is out of range or the file is missing.
#######################################################################
gen_valid_match_tasks <- function(st) {

  match_tasks <- gen_match_tasks(param$match_yr_st, param$match_yr_end, param$lags_leads)
  cat(glue("Generated {length(match_tasks$qry_yrs)} total task combinations"), "\n")

  # Check file existence and year ranges
  valid_tasks <- rep(TRUE, length(match_tasks$qry_yrs))

  for (i in seq_along(match_tasks$qry_yrs)) {
    univ_yr <- match_tasks$univ_yrs[i]

    # Check universe year is within weight range
    if (univ_yr < param$weight_yr_st || univ_yr > param$weight_yr_end) {
      cat(glue("Out of range universe year: {univ_yr}"), "\n")
      valid_tasks[i] <- FALSE
      next
    }

    # Check universe file exists
    file_name <- glue("{files$univ_name}{univ_yr}.csv")
    if (!file.exists(file.path(path$in_univ, file_name))) {
      cat(glue("Missing universe file for year {univ_yr}: {file_name}"), "\n")
      valid_tasks[i] <- FALSE
    }
  }

  # Filter to valid tasks only
  match_tasks$qry_yrs  <- match_tasks$qry_yrs[valid_tasks]
  match_tasks$univ_yrs <- match_tasks$univ_yrs[valid_tasks]
  match_tasks$labels   <- match_tasks$labels[valid_tasks]

  cat(glue("After validation: {length(match_tasks$qry_yrs)} valid tasks for state {st}"), "\n")

  match_tasks
}


#######################################################################
# run_match_task(): Run a single matching task
  # Deletes existing output files > runs gen_nameAdd_dists()
#######################################################################
run_match_task <- function(i, st, match_tasks) {

  qry_yr      <- match_tasks$qry_yrs[i]
  univ_yr     <- match_tasks$univ_yrs[i]
  save_label  <- match_tasks$labels[i]

  start_time <- format(Sys.time(), "%Y-%m-%d %H:%M")

  cat(glue("=== TASK {i} START ==="), "\n")
  cat(glue("State: {st}"), "\n")
  cat(glue("Query Year: {qry_yr}"), "\n")
  cat(glue("Universe Year: {univ_yr}"), "\n")
  cat(glue("Label: {save_label}"), "\n")
  cat(glue("Start Time: {start_time}"), "\n")
  cat("====================", "\n\n")

  # Delete existing files to ensure clean processing
  soft_geo_file <- file.path(path$out_soft_geo, glue("{files$dists}{st}_{qry_yr}{save_label}.rds"))
  if (file.exists(soft_geo_file)) {
    unlink(soft_geo_file)
    cat(glue("Deleted existing soft_geo file: {basename(soft_geo_file)}"), "\n")
  }

  # Delete existing match files for all betas
  for (beta in param$beta_list) {
    beta_scale <- beta * 100
    match_file <- file.path(path$out_ann_matches, glue("{files$top_match_ann}{st}_{qry_yr}_beta{beta_scale}{save_label}.rds"))
    if (file.exists(match_file)) {
      unlink(match_file)
      cat(glue("Deleted existing match file: {basename(match_file)}"), "\n")
    }
  }

  # Run the name and distance matching
  cat("\nStarting distance calculation and matching...", "\n")
  gen_nameAdd_dists(st, qry_yr, univ_yr, save_label)

  end_time <- format(Sys.time(), "%Y-%m-%d %H:%M")
  cat("\n")
  cat(glue("=== TASK {i} COMPLETED ==="), "\n")
  cat(glue("End Time: {end_time}"), "\n")
  cat("========================", "\n", "\n", "\n")
}


#######################################################################
# coord_matches(): Wrapper that generates tasks and parallelizes them
#######################################################################
coord_matches <- function(st) {

  match_tasks <- gen_valid_match_tasks(st)

  lapply(seq_along(match_tasks$qry_yrs), run_match_task, st = st, match_tasks = match_tasks) |>
    futurize(scheduling = param$scheduling,
             globals = global_vars_coord,
             packages = packages_vector)

  cat(glue("Completed all matching tasks for state {st}"), "\n")
}