#######################################################################
# Calculating the weights for each employer name 
  # Always state specific with separate files for both matching datasets 
#######################################################################


#######################################################################
# Weight function
#######################################################################

#----unique_weights()----------
  # Function that generates the TF-IDF for each word in matrix A
unique_weights <- function(word_dt, idf_dt, orig_names) {
  # word_dt: a matrix where each entry is a word.
  # idf_dt: a data.table with columns "words_unq" and "inv_share".
  # orig_names: the original character vector of names that we use as keys
  # Returns a data.table with columns:
  #    cleaned_name
  #    weight_names
  #    weights

  # Get the dimensions of A.
  n_row <- nrow(word_dt)
  n_col <- ncol(word_dt)
  

  # Convert the matrix A to long format.
  # Use t(word_dt) to ensure words from the same row remain contiguous.
  dt <- data.table(
    row = rep(seq_len(n_row), each = n_col),
    word = as.vector(t(word_dt))
  )

  # Remove any empty strings.
  dt <- dt[word != ""]
  
  # If there are no valid words at all, return empty data.table
  if (nrow(dt) == 0) {
    return(data.table(
      cleaned_name = orig_names,
      weight_names = vector("list", n_row),
      weights = vector("list", n_row)
    ))
  }
  
  # Compute frequency (count) of each word per row.
  dt_freq <- dt[, .(freq = .N), by = .(row, word)]
  
  # Compute the total number of words per row.
  dt_freq[, total := sum(freq), by = row]
  
  # Calculate term frequency (tf) for each word in its row.
  dt_freq[, tf := freq / total]
  
  # Merge with the idf values.
  # Here we join dt_freq$word with idf_dt$words_unq.
  dt_freq <- merge(dt_freq, idf_dt, by.x = "word", by.y = "words_unq", all.x = TRUE)
  
  # Compute the raw TF-IDF score.
  dt_freq[, tfidf := tf * inv_share]
  
  # Compute the Euclidean norm of the tfidf vector for each row.
  dt_freq[, norm := sqrt(sum(tfidf^2)), by = row]
  
  # Normalize the TF-IDF scores to get final weights.
  dt_freq[, weight := tfidf / norm]

  # For each row, collect the normalized weights as lists.
  result <- dt_freq[, .(weight_names = list(word), weights = list(weight)), by = row]

  # Ensure that every row (from 1 to n) is represented, even if it had no valid words.
    # Merging back on the cleaned names
    # The cleaned names will differ from the weight_names for names with duplicate words

  all_rows <- data.table(row = seq_len(n_row), cleaned_name = orig_names)
  result <- merge(all_rows, result, by = "row", all.x = TRUE)
  result[, row := NULL]

}



#######################################################################
# Wrapper function for running from 01_run_all.R
#######################################################################
calc_weights <- function(st) {


  #######################################################################
  # Loading separate name datasets for the query and universe names 
      # We use both the name list an data.table for the weight construction
  #######################################################################
  qry_names <- gen_sep_names(
      yr_st = param$weight_yr_st,
      yr_end = param$weight_yr_end,
      state = st,
      datasets = "qry"
  )

  univ_names <- gen_sep_names(
      yr_st = param$weight_yr_st,
      yr_end = param$weight_yr_end,
      state = st,
      datasets = "univ"
  )


  #######################################################################
  # Calculating the name-specific weights 
  #######################################################################

  ##### Overall versus state-specific IDF
  if (param$state_weights == 1) {
      idf_file <- file.path(path$out_weights, glue("{files$idf}{st}.rds"))
  } else {
      idf_file <- file.path(path$out_weights, glue("{files$idf}all.rds"))
  }
  idf_list <- readRDS(idf_file)


  ##### Query weights
  qry_weights <- unique_weights(
      qry_names$all_names_sep, 
      idf_list, 
      qry_names$all_names)

  saveRDS(qry_weights, file.path(path$out_weights, glue("{files$qry_weights}{st}.rds")))
  cat(glue("Query Weights Generated for state: {st}"), "\n")
  rm(qry_weights, qry_names)

  ##### Universe weights
  univ_weights <- unique_weights(
    univ_names$all_names_sep, 
    idf_list, 
    univ_names$all_names)

  saveRDS(univ_weights, file.path(path$out_weights, glue("{files$univ_weights}{st}.rds")))
  cat(glue("Universe Weights Generated for state: {st}"), "\n")
  rm(univ_weights, univ_names)
}