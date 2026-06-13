#######################################################################
# Misc helper functions
#######################################################################


#----print_step_message()----------
  # Helper function for consistent step message formatting
print_step_message <- function(message, time = Sys.time()) {
  cat("\n")
  cat("----------------------------\n")
  cat(message, "\n")
  cat("Time:", format(time), "\n")
  cat("----------------------------\n")
  cat("\n")
}


#----clean_name()----------
  # Standardize firm names before matching.
  # INPUT(s): character vector of raw names.
  # OUTPUT(s): character vector with punctuation removed, accents transliterated,
  #            repeated spaces collapsed, and leading initials joined.
clean_name <- function(names_in) {

  ##### Standardize punctuation, accents, and spaces
  names_in <- str_replace_all(names_in, "[[:punct:]]", "")
  names_in <- iconv(names_in, from = "UTF-8", to = "ASCII//TRANSLIT")
  names_in <- str_replace_all(names_in, "[[:space:]]+", " ")

  ##### Join separated leading initials
    # Example: "A B C Trucking" -> "ABC Trucking"
  names_in <- str_replace_all(names_in, "^([a-zA-Z0-9])[ ]([a-zA-Z0-9])[ ]([a-zA-Z0-9])[ ]", "\\1\\2\\3 ")
  names_in <- str_replace_all(names_in, "^([a-zA-Z0-9])[ ]([a-zA-Z0-9])[ ]", "\\1\\2 ")
}


#----get_save_label()----------
  # Generate file suffix based on lag/lead value.
  # Negative values become L{abs(value)}, non-negative become F{value}.
get_save_label <- function(lag_lead_value) {
  if (lag_lead_value < 0) {
    save_label <- glue("_L{abs(lag_lead_value)}")
  } else {
    save_label <- glue("_F{lag_lead_value}")
  }

  save_label
}


#----gen_match_tasks()----------
  # Generate all combinations of query years and lag/lead values.
  # Returns a list with components:
  #   qry_yrs  - integer vector of query years
  #   univ_yrs - integer vector of universe years corresponding to each query year + lag/lead
  #   labels   - character vector of suffixes (e.g. "_L1", "_F2") based on lag/lead value
gen_match_tasks <- function(match_yr_st, match_yr_end, lags_leads) {
  
  match_tasks <- list(
    qry_yrs = integer(0),
    univ_yrs = integer(0), 
    labels = character(0)
  )
  
  for (qry_yr in match_yr_st:match_yr_end) {
    for (lag_lead in lags_leads) {
      univ_yr <- qry_yr + lag_lead
      save_label <- get_save_label(lag_lead)
      
      match_tasks$qry_yrs <- c(match_tasks$qry_yrs, qry_yr)
      match_tasks$univ_yrs <- c(match_tasks$univ_yrs, univ_yr)
      match_tasks$labels <- c(match_tasks$labels, save_label)
    }
  }

  match_tasks
}
