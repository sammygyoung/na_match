#######################################################################
# Defines functions that load and standardize raw matching CSV files.
#
# clean_import_qry() and clean_import_univ() do the following:
  # 1. Load the input dataset.
  # 2. Rename custom source variables to the standardized names.
  # 3. Filter the dataset based on year and state.
  # 4. Return a data.table with the original data + a cleaned name variable.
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


##### Query names
clean_import_qry <- function(state, year) {

  cat(glue("Loading query data for {state} for year {year}"), "\n")  # Loading the input query dataset

  # Check if query file exists before attempting to load
  qry_file_path <- file.path(path$in_query, glue("{files$qry_file}.csv"))

  if (!file.exists(qry_file_path)) {
    warning(glue("The query file for year {year} and state {state} does not exist: {qry_file_path}"))
    qry_dt <- data.table(cleaned_name = character(0))
    return(qry_dt)
  }

  qry_dt <- fread(qry_file_path, na.strings = ".")
  rename_input_vars(
    match_dt = qry_dt,
    source_names = param$qry_names,
    dataset_label = "query file"
  )


  ##### Filtering based on year and state
  # Defining a new year variable to avoid confusion with the column name
  year_input <- year
  
  if (year != "all") {
    qry_dt <- qry_dt[year == year_input, ]
  }
  
  if (state != "all") {
    qry_dt <- qry_dt[match_state == state, ]
  }


  ##### Cleans the names + filters empty names 
  if (nrow(qry_dt) > 0) {

    # Adding a cleaned name column to the data.table
    qry_dt[, cleaned_name := clean_name(match_name)]

    # Dropping rows where all entries are NA or empty
    qry_dt <- qry_dt[!is.na(cleaned_name) & cleaned_name != "", ]

  } else {
    qry_dt <- data.table(cleaned_name = character(0))
  }

  
  ##### Returning the query data.table
  qry_dt
}


##### Universe names
clean_import_univ <- function(state, year) {

  cat(glue("Loading universe data for {state} for year {year}"), "\n")

  # Checking that year isn't set to "all"
  if (year == "all") {
    stop("Cannot load all universe data with the all option")
  }

  # Check if universe file exists before attempting to load
  univ_file_path <- file.path(path$in_univ, glue("{files$univ_name}{year}.csv"))
  if (!file.exists(univ_file_path)) {
    warning(glue("The universe file for year {year} and state {state} does not exist: {univ_file_path}"))

    # Return empty structure consistent with the case when nrow(univ_dt) == 0
    univ_dt <- data.table(cleaned_name = character(0))
    return(univ_dt)
  }

  # Loading the input universe dataset
  univ_dt <- fread(univ_file_path, na.strings = ".")
  rename_input_vars(
    match_dt = univ_dt,
    source_names = param$univ_names,
    dataset_label = glue("universe file for year {year}"),
    file_year = year
  )


  ##### Filtering based on year and state
  if (state != "all") {
    univ_dt <- univ_dt[match_state == state, ]
  }


  ##### Cleans the names + filters empty names 
  if (nrow(univ_dt) > 0) {

    # Adding a cleaned name column to the data.table
    univ_dt[, cleaned_name := clean_name(match_name)]

    # Dropping rows where all entries are NA or empty
    univ_dt <- univ_dt[!is.na(cleaned_name) & cleaned_name != "", ]

  } else {
    univ_dt <- data.table(cleaned_name = character(0))
  }
  
  ##### Returning the universe data.table
  univ_dt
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
      function(y) clean_import_qry(state = state, year = y)[, .(cleaned_name)]
    )
  } else {
    qry_name_list = list()
  }

  # Universe files 
  if (datasets != "qry") {
    univ_name_list <- lapply( 
      year_list, 
      function(y) clean_import_univ(state = state, year = y)[, .(cleaned_name)]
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
