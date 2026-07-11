#######################################################################
# Step 1: Clean-and-partition pass over the raw input CSVs.
#
# Reads each national input CSV once, standardizes the names once, and
# writes one uncompressed RDS slice per state-year under
# path$out_clean_inputs. load_qry_slice()/load_univ_slice() then read
# these slices instead of re-parsing the national files for every
# state-year task.
#
# run_flags$partition_inputs = 1 deletes and rebuilds the slices;
# 0 reuses the existing slices.
#######################################################################


#######################################################################
# Per-file partition tasks (parallelized with futurize in 00_run_all.R)
#######################################################################

#----validate_input_ids()----------
  # Enforce the documented unique, nonmissing input-ID contract.
  # INPUT(s): renamed national data.table and a dataset label for errors.
  # OUTPUT(s): invisible NULL; stops before writing invalid slices.
validate_input_ids <- function(match_dt, dataset_label) {

  if (anyNA(match_dt$match_id)) {
    stop(glue("Missing match IDs in {dataset_label}."))
  }
  if (anyDuplicated(match_dt$match_id)) {
    stop(glue("Duplicate match IDs in {dataset_label}."))
  }
  invisible(NULL)
}

#----write_state_year_slices()----------
  # Clean the names on a renamed national table and write one RDS slice per
  # (year, state) pair present in the data.
  # INPUT(s): renamed data.table (modified by reference to add cleaned_name),
  #           slice file-name prefix (files$clean_qry or files$clean_univ).
  # OUTPUT(s): writes {prefix}{year}_{state}.rds files under
  #            path$out_clean_inputs; returns the number of slices written.
write_state_year_slices <- function(clean_dt, file_prefix) {

  ##### Cleaning the names once for the whole national table + dropping empty names
    # clean_name() is row-wise, so cleaning before slicing matches the
    # previous clean-after-filter behavior exactly.
  clean_dt[, cleaned_name := clean_name(match_name)]
  clean_dt <- clean_dt[!is.na(cleaned_name) & cleaned_name != ""]

  ##### One slice per (year, state) present in the data
    # split() preserves the raw-file row order within each slice; no keys are
    # set and no columns are dropped, so each slice is identical to importing
    # and filtering the raw file for that state-year.
  slice_list <- split(clean_dt, by = c("year", "match_state"))
  for (slice in slice_list) {
    slice_file <- glue("{file_prefix}{slice$year[1]}_{slice$match_state[1]}.rds")
    saveRDS(slice, file.path(path$out_clean_inputs, slice_file), compress = FALSE)
  }

  length(slice_list)
}


#----partition_univ_year()----------
  # Read, clean, and slice one universe year file.
  # INPUT(s): universe year.
  # OUTPUT(s): writes the year's state slices under path$out_clean_inputs.
partition_univ_year <- function(yr) {

  univ_file_path <- file.path(path$in_univ, glue("{files$univ_name}{yr}.csv"))
  if (!file.exists(univ_file_path)) {
    warning(glue("The universe file for year {yr} does not exist: {univ_file_path}"))
    return(0L)
  }

  cat(glue("Partitioning universe data for year {yr}"), "\n")
  univ_dt <- fread(univ_file_path, na.strings = ".")
  rename_input_vars(
    match_dt = univ_dt,
    source_names = param$univ_names,
    dataset_label = glue("universe file for year {yr}"),
    file_year = yr
  )
  validate_input_ids(univ_dt, glue("universe file for year {yr}"))
  write_state_year_slices(univ_dt, files$clean_univ)
}


#----partition_qry()----------
  # Read, clean, and slice the single national query file.
  # OUTPUT(s): writes the query (year, state) slices under path$out_clean_inputs.
partition_qry <- function() {

  qry_file_path <- file.path(path$in_query, glue("{files$qry_file}.csv"))
  if (!file.exists(qry_file_path)) {
    warning(glue("The query file does not exist: {qry_file_path}"))
    return(0L)
  }

  cat("Partitioning query data", "\n")
  qry_dt <- fread(qry_file_path, na.strings = ".")
  rename_input_vars(
    match_dt = qry_dt,
    source_names = param$qry_names,
    dataset_label = "query file"
  )
  validate_input_ids(qry_dt, "query file")
  write_state_year_slices(qry_dt, files$clean_qry)
}
