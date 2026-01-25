#######################################################################
# Calculating the IDF
  # State specific -> separate calculations for each state
  # All states -> one IDF saved for all states
  # Note: Uses unique names only to correctly calculate document frequency (each name counted once)
#######################################################################


#----------------------------------------------------------------------------------
# Functions to generate the IDF
#----------------------------------------------------------------------------------

#----gen_idf()----------
  # Function that takes a matrix of names (each row is one name and each column is one word) 
  # Returns a listing all unique words and the number of names they occur in (the Inverse Document Frequency)
  # The count is different than counting how many times the word occurs in the matrix. Instead, it counts how many rows contain the word at least once.
gen_idf <- function(name_mat) {

  # Convert the matrix to a data.table in long format.
  # Each row in the new table represents one cell from the matrix.
  # The 'row' column tells you which original row the word came from.
  # Example input: 
    # John | John | Store 
    # John | Doe  | Store 
  #Example Output
    # row | word
    # 1   | John
    # 1   | John
    # 1   | Store
    # 2   | John
    # 2   | Doe

  name_dt <- data.table(
    row = rep(seq_len(nrow(name_mat)), each = ncol(name_mat)),
    words_unq = as.vector(t(name_mat))
  )

  # Remove empty strings + keep unique words within name
    # This ensures that if a word appears multiple times in one name (row), it’s only counted once.
  name_dt <- name_dt[words_unq != ""]
  name_dt <- unique(name_dt)

  # Count the number of rows in which each word appears.
  idf_list <- name_dt[, .N, by = words_unq]

  # Generate the inverse share
  idf_list[, inv_share := log(nrow(name_mat)) - log(N)]
  idf_list[, N := NULL]

  setorder(idf_list, -inv_share)
  idf_list
}


#----load_calc_idf()----------
  # Loads the data for a specific state + calculates the IDF
load_calc_idf <- function(state) {


  ##### Loading the names across all years (we only need the data.table return)
  all_names_sep <- gen_sep_names(
    yr_st = param$weight_yr_st,
    yr_end = param$weight_yr_end,
    state = state, 
    datasets = "both"
  )$all_names_sep


  ##### Calculating the IDF 
  idf_list_all <- gen_idf(all_names_sep)
  setkey(idf_list_all, words_unq)

  saveRDS(idf_list_all, file.path(dir$out_weights, glue("{file$idf}{state}.rds")))
}


#----------------------------------------------------------------------------------
# Calculating the IDF for all states
#----------------------------------------------------------------------------------
if (param$state_weights == 1) {  
  for (st in param$st_list) {
    load_calc_idf(st)
    print_step_message(glue("IDF Generated for State: {st}"))
  }
} else {
  load_calc_idf("all")
  print_step_message("IDF Generated for All States")
}
