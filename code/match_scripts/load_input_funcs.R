#######################################################################
# Defines functions that load the cleaned matching input slices.
#
# load_qry_slice() and load_univ_slice() read the per-state-year slices
# written by the partition step (01_partition_inputs.R) and return a
# data.table with the original data + a cleaned name variable, identical
# to what filtering and cleaning the raw national CSVs would produce.
#
# rename_input_vars() renames custom source variables to the standardized
# names; it is used by the partition pass.
#
# gen_sep_names() does the following:
  # 1. Loads all cleaned names for a state + year list.
  # 2. Returns unique names and a data.table with each word separated.
#######################################################################


#######################################################################
# Source schema helpers
#######################################################################

#----rename_input_vars()----------
  # Rename input variables to the standardized names.
  # INPUT(s): raw data.table, source-name list, and year
    # The year is only used for universe files where the year is not present in the raw data
    # Do not pass a year to the query files since they have a year column that we don't want 
    # to overwrite
  # OUTPUT(s): modifies match_dt by reference to create match_id, year,
  #            match_name, match_state, match_lat, and match_lon.
rename_input_vars <- function(
  match_dt,
  source_names,
  dataset_label,
  file_year = NULL) {

  ##### Define canonical matching variable names
    # Query files carry a source year. Universe files infer year from file name.
  canonical_names <- c(
    id    = "match_id",
    year  = "year",
    name  = "match_name",
    state = "match_state",
    lat   = "match_lat",
    lon   = "match_lon"
  )

  # Checking that each name in source_names is actually present in the data.table
  missing_cols <- setdiff(unlist(source_names, use.names = FALSE), names(match_dt))
  if (length(missing_cols) > 0) {
    stop(glue(
      "Missing required columns in {dataset_label}: {paste(missing_cols, collapse = ', ')}"
    ))
  }

  ##### Rename source variables to the names used by matching code
  source_vec <- unlist(source_names, use.names = TRUE)
  target_vec <- canonical_names[names(source_vec)]

  setnames(
    match_dt,
    old = unname(source_vec),
    new = unname(target_vec)
  )


  ##### Fillin in the year for the universe files
    # This overwrites a year column when it is present.
  if (!is.null(file_year)) {
    match_dt[, year := file_year]
  }
}


#----read_clean_slices()----------
  # Read cleaned input slices written by the partition step.
  # INPUT(s): slice file-name prefix (files$clean_qry or files$clean_univ),
  #           year and state ("all" expands to every value present).
  # OUTPUT(s): data.table of the matching slices (all raw columns +
  #            cleaned_name); the usual empty structure when none exist.
  # NOTE: per-state-year reads return the exact raw-file row order. For
  #       "all" reads the rows come back grouped by slice file instead --
  #       consumed only by the step 1/2 name collection (gen_sep_names ->
  #       unique()), where row order does not affect the saved outputs.
read_clean_slices <- function(file_prefix, year, state) {

  # Guard against a run where the partition step never built any slices
  if (length(list.files(path$out_clean_inputs)) == 0) {
    stop("Cleaned input slices not found. Run with run_flags$partition_inputs <- 1 to build them.")
  }

  ##### Resolving the slice files
    # A missing slice for a valid partition means no data for that
    # state-year (empty slices are never written).
  if (year != "all" && state != "all") {
    slice_files <- file.path(path$out_clean_inputs, glue("{file_prefix}{year}_{state}.rds"))
    slice_files <- slice_files[file.exists(slice_files)]
  } else {
    year_pat  <- if (year == "all") "[0-9]+" else year
    state_pat <- if (state == "all") ".*" else state
    slice_files <- list.files(
      path$out_clean_inputs,
      pattern = glue("^{file_prefix}{year_pat}_{state_pat}\\.rds$"),
      full.names = TRUE
    )
  }

  ##### Reading + stacking the slices
  if (length(slice_files) == 0) {
    return(data.table(cleaned_name = character(0)))
  }

  slice_list <- lapply(slice_files, readRDS)
  rbindlist(slice_list, use.names = TRUE)
}


##### Query names
load_qry_slice <- function(state, year) {

  cat(glue("Loading query data for {state} for year {year}"), "\n")

  read_clean_slices(files$clean_qry, year = year, state = state)
}


##### Universe names
load_univ_slice <- function(state, year) {

  cat(glue("Loading universe data for {state} for year {year}"), "\n")

  # Checking that year isn't set to "all"
  if (year == "all") {
    stop("Cannot load all universe data with the all option")
  }

  read_clean_slices(files$clean_univ, year = year, state = state)
}


#----gen_sep_names()----------
  # Function that loads all the cleaned names for a state + year list
  # Returns a list of unique names and a data.table with the each word separated in a different column
gen_sep_names <- function(
  yr_st, 
  yr_end,
  state,
  datasets # Option that equals "qry", "univ", or "both"
) {

  # Checking the data.set option
  if (!(datasets %in% c("qry", "univ", "both"))) {
    stop("Invalid datasets option for gen_sep_names")
  }


  ##### Generating a list of the cleaned_name values across all weight years 
  year_list <- yr_st:yr_end

  # Query files
  if (datasets != "univ") {
    qry_name_list <- lapply( 
      year_list, 
      function(y) load_qry_slice(state = state, year = y)[, .(cleaned_name)]
    )
  } else {
    qry_name_list = list()
  }

  # Universe files 
  if (datasets != "qry") {
    univ_name_list <- lapply( 
      year_list, 
      function(y) load_univ_slice(state = state, year = y)[, .(cleaned_name)]
    )
  } else {
    univ_name_list <- list()
  }


  ##### Append them all together
  all_name_list <- c(qry_name_list, univ_name_list)
  all_names <- rbindlist(
    all_name_list,
    use.names = TRUE,   
    fill      = TRUE
  )


  ##### Keeping unique names + splitting into a data.table with one word per column
  all_names <- unique(all_names)
  all_names_sep <- str_split(all_names$cleaned_name, " ", simplify = TRUE)
  all_names_sep <- as.data.table(all_names_sep)


  ##### Returning the name list + the separated data.table
  list(all_names = all_names$cleaned_name, 
       all_names_sep = all_names_sep)
}
