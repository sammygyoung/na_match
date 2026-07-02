#######################################################################
# Generate soft TF-IDF and geographic distances, then create matches
# Input: st, qry_yr, univ_yr, save_label (from coordinator)
# Output: name_geo_scores intermediate file and final match files for all betas
#######################################################################

gen_nameAdd_dists <- function(st, qry_yr, univ_yr, save_label) {

  ##### List to track the run-time of each step
    # Started before the imports so the load time includes them
  t0 <- Sys.time()
  match_step_times <- list()


  #######################################################################
  # Checking for non-empty query and universe data -> exiting if empty
  #######################################################################


  ##### Loading the query and universe datasets
  qry_dt <- load_qry_slice(st, qry_yr)
  univ_dt <- load_univ_slice(st, univ_yr)


  ##### Check if both datasets are valid
  qry_valid <- nrow(qry_dt) > 0
  univ_valid <- nrow(univ_dt) > 0

  if (!qry_valid) {
    warning(glue("SKIPPING: No valid query data for year {qry_yr} in state {st}"), "\n")
  }

  if (!univ_valid) {
    warning(glue("SKIPPING: No valid universe data for year {univ_yr} in state {st}"), "\n")
  }


  ##### Running matching only if both datasets are valid
  if (qry_valid && univ_valid) {


    #######################################################################
    # Load weight files and query/universe data
    #######################################################################

    ##### Load weight files
    qry_weight_dct <- readRDS(file.path(path$out_weights, glue("{files$qry_weights}{st}.rds")))
    univ_weight_dct <- readRDS(file.path(path$out_weights, glue("{files$univ_weights}{st}.rds")))

    ##### Merging the weights onto the main data.table - keeping all observations in the qry_dt and univ_dt
    qry_dt <- qry_weight_dct[qry_dt, on = "cleaned_name"]
    univ_dt <- univ_weight_dct[univ_dt, on = "cleaned_name"]
    rm(qry_weight_dct, univ_weight_dct)

    # Saving run time
    match_step_times$load <- Sys.time() - t0




    #######################################################################
    # Calculating soft TF-IDF and geographic distances
      # NOTE: we always pass the functions the weight_names. These names 
      # have duplicates stripped, so they line up with the weights. They 
      # are also character lists rather than just the name as a string
    #######################################################################


    # -------------------------------------
    ##### Common word name filtering
    # -------------------------------------
    t0 <- Sys.time()
    cat(glue("Filtering names for {st}, qry_yr={qry_yr}, univ_yr={univ_yr}..."), "\n")

      filtered_names <- name_match_filter(
        univ_name_clean = univ_dt$cleaned_name,
        qry_names     = qry_dt$weight_names,
        univ_names    = univ_dt$weight_names,
        common_word   = param$common_word
      )
    match_step_times$filter <- Sys.time() - t0


    # -------------------------------------
    ##### Geographic distances 
    # -------------------------------------
    t0 <- Sys.time()
    cat(glue("Calculating geographic distances for {st}, qry_yr={qry_yr}, univ_yr={univ_yr}..."), "\n")

      ##### Adding radian coordinates for geographic calculations
      qry_dt[, `:=`(
          rlat = match_lat * pi / 180,
          rlon = match_lon * pi / 180
      )]

      univ_dt[, `:=`(
          rlat = match_lat * pi / 180,
          rlon = match_lon * pi / 180
      )]

      geo_dists <- geo_dist(
        qry_lon = qry_dt$rlon,
        qry_lat = qry_dt$rlat,
        univ_lon = univ_dt$rlon,
        univ_lat = univ_dt$rlat,
        d_max = param$d_max,
        skip_mat = filtered_names
      )

      ##### Create logical sparse skip matrix for the TFIDF distances
          # Saving with repr = "R" because we subset rows in soft_tfidf_dist()
      rm(filtered_names)
      skip_mat <- !is.na(geo_dists) & geo_dists != 0
      skip_mat <- as(skip_mat, "RsparseMatrix")
    match_step_times$geo_dist <- Sys.time() - t0


    # -------------------------------------
    ##### Soft TF-IDF distances 
    # -------------------------------------
    t0 <- Sys.time()
    cat(glue("Calculating soft TF-IDF distances for {st}, qry_yr={qry_yr}, univ_yr={univ_yr}..."), "\n")  

      tfidf_scores <- soft_tfidf_dist(
        qry_names    = qry_dt$weight_names,
        qry_weights  = qry_dt$weights,
        univ_names   = univ_dt$weight_names,
        univ_weights = univ_dt$weights,
        skip_mat     = skip_mat,
        theta        = param$theta,
        jw_p         = param$jw_p,
        s_min        = param$s_min
      )
    rm(skip_mat)
    match_step_times$soft_tfidf <- Sys.time() - t0


    ##### Save intermediate results
    name_geo_scores <- list(
      geo_dists = geo_dists,
      tfidf_scores = tfidf_scores
    )
    saveRDS(name_geo_scores, file.path(path$out_soft_geo, glue("{files$dists}{st}_{qry_yr}{save_label}.rds")))


    #######################################################################
    # Generating matches for all beta values
    #######################################################################

    # Identify additional variables to preserve from the query file.
    # Canonical matching fields are excluded because they are either used
    # internally or written explicitly by get_top_matches().
    normal_vars <- c(
      "match_id",
      "cleaned_name",
      "weight_names",
      "weights",
      "year",
      "match_name",
      "match_state",
      "match_lat",
      "match_lon",
      "rlat",
      "rlon"
    )
    additional_vars <- setdiff(names(qry_dt), normal_vars)

    t0 <- Sys.time()
    ##### Generate matches for all beta values
    for (beta in param$beta_list) {
      beta_scale <- beta * 100
      
      top_matches_qry <- get_top_matches(
        qry_dt         = qry_dt,
        univ_dt        = univ_dt,
        qry_id_var     = param$qry_names$id,
        univ_id_var    = param$univ_names$id,
        add_vars       = additional_vars,
        tfidf_scores   = tfidf_scores,
        geo_dists      = geo_dists,
        d_max          = param$d_max,
        beta           = beta,
        gamma          = param$gamma,
        n_matches      = param$n_matches,
        univ_yr        = univ_yr
      )

      saveRDS(top_matches_qry, file.path(path$out_ann_matches, glue("{files$top_match_ann}{st}_{qry_yr}_beta{beta_scale}{save_label}.rds")))
    }

    ##### Cleaning up
    rm(qry_dt, univ_dt, geo_dists, tfidf_scores, top_matches_qry)

    match_step_times$get_top <- Sys.time() - t0
    cat(glue("05 completed: {st}, qry_yr={qry_yr}, univ_yr={univ_yr}, all betas processed"))


    ##### Printing the timing summary
    cat("\n======== TIMING SUMMARY ========\n")
    for (nm in names(match_step_times)) {
      secs <- as.numeric(match_step_times[[nm]], units = "secs")
      cat(sprintf("%-12s : %6.1f sec\n", nm, secs))
    }
    cat("================================\n")

  }
}
