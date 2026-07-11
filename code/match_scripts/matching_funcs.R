#######################################################################
# MAIN MATCHING FUNCTIONS
  # name_match_filter(): 
       # filters the set of potential name matches based on shared words and the first letters of the names.
  # geo_dist():
       # calculates the geographic distance between the coordinates. Only runs on the pairs of names that 
       # pass the name filter.
  # soft_tfidf_dist(): 
       # calculates the soft TF-IDF distances between the query and universe names. Only runs on name pairs 
       # that pass the name filter and are within the geographic distance threshold.

# HELPER FUNCTIONS
  # gen_jw_mat():
       # generates a matrix of Jaro-Winkler distances between words in the query and universe names.
  # dist_haversine():
       # vectorized function that calculates the haversine distance between latitudes and longitudes
#######################################################################


#----name_match_filter()----------
# Filters query and universe names by requiring at least one shared word (or, for single‐word names, matching first letter)
name_match_filter <- function(
  univ_name_clean,
  qry_names,
  univ_names,
  common_word = 1) {

  n_qry <- length(qry_names)
  n_univ <- length(univ_names)

  if (common_word == 0) {
    return(matrix(TRUE, n_qry, n_univ))
  }

  ##### Step 1: build map of each unique word in univ_words to its rows
      # Return is a named list with entries like the following: 
        # $ 1ST           : int [1:2] 1 2
        # $ MANUFACTURING : int [1:6] 1 2 102 141 273 274
        # $ MARINE        : int [1:7] 1 2 48 74 210 211 312

  # Keeping the unique words for each name
  univ_names_unq <- lapply(univ_names, unique)

  # Using split to create a map from each unique word to the indices of the rows that contain it
  idx_map <- split(
    rep.int(seq_along(univ_names_unq), lengths(univ_names_unq)),   # indices k  (1,1,2,2,2,3, …)
    unlist(univ_names_unq, use.names = FALSE)              # words      ("ABC","INC","ABC", …)
  )

  ##### Step 2: building a map from the first letter of each univ name to all the rows that start 
      # with that letter. We can't use univ_names here because it doesn't retain the word order.
  univ_first_let <- substring(univ_name_clean, 1, 1)
  letter_map <- split(seq_along(univ_first_let), univ_first_let)


  ##### Step 3: loop through each word in qry_names. Depending on whether it is a single-word name: 
      # Single-word names -> return all rows in univ_names that start with the same letter
      # Multi-word names -> return all rows in univ_names that contain any of the words in the name

  # To store the row and column indices for the sparse matrix  
  rows <- integer(0)
  cols <- integer(0)

  # Pre-allocating some calculations
  qry_names_unq <- lapply(qry_names, unique)
  len_names_qry <- lengths(qry_names)

  for (j in seq_along(qry_names)) {
    name <- qry_names[[j]]

    # All rows in univ_names that contain any of the words in name
      # We use these rows for both single- and multi-word names
    ks <- unlist(idx_map[qry_names_unq[[j]]], use.names = FALSE)

    # Single-word names -> also include all rows in univ_names that start with the same letter
    if (len_names_qry[j] == 1) {
      first_letter <- substring(name, 1, 1)
      ks_letter <- letter_map[[first_letter]]

      # Combine and get unique values
      ks <- unique(c(ks_letter, ks))
    }

    # Saving the row indices for the sparse matrix
    if (length(ks)) {
      rows <- c(rows, rep.int(j, length(ks)))
      cols <- c(cols, ks)
    }
  }


  ##### Step 4: Create a sparse matrix with the row and column indices
  name_mat <- sparseMatrix(
    i    = rows,
    j    = cols,
    dims = c(n_qry, n_univ),
    x    = TRUE,
    repr = "T"
  )

  return(name_mat)
}


#----dist_haversine()----------
  # Haversine function when lat / lon already in radians
  # Helper function for geo_dist()
dist_haversine <- function(rlon1, rlat1, rlon2, rlat2) {  

  R <- 3959 # Earth mean radius [mi]
  d_rlon <- (rlon2 - rlon1)
  d_rlat <- (rlat2 - rlat1)

  a <- sin(d_rlat / 2)^2 + cos(rlat1) * cos(rlat2) * sin(d_rlon / 2)^2
  c <- 2 * asin(pmin.int(1, sqrt(a)))

  d <- R * c # Distance in miles
}


#----geo_dist()----------
  # Takes in two sets of latitude longitudes, and calculate the matrix of distances
  # we can top censor at a value (that also indicates missings)  
  # We have the max be 0 (so that the matrix can be sparse)
geo_dist <- function(
  qry_lon, 
  qry_lat, 
  univ_lon, 
  univ_lat, 
  d_max, 
  skip_mat) {
  
  n_qry   <- length(qry_lon)
  n_univ  <- length(univ_lon)

  # Retrieving the indices of the rows and columns that pass the name filter
  idx <- which(skip_mat, arr.ind = TRUE)

  # Calculating the Haversine distances for the filtered indices
  dvec <- dist_haversine(qry_lon[idx[, 1]], qry_lat[idx[, 1]],
                         univ_lon[idx[, 2]], univ_lat[idx[, 2]]) - d_max

  # Filtering out the distances that are within the threshold
  to_keep <- !is.na(dvec) & (dvec < 0)

  # Saving the distances that pass the threshold in the sparse matrix format
    # Saving with repr = "R" so we can quickly access columns to generate skip_mat
    # for the tfidf comparison filtering. 
  dist_mat <- sparseMatrix(i    = idx[to_keep, 1],
                          j     = idx[to_keep, 2],
                          x     = dvec[to_keep],
                          dims  = c(n_qry, n_univ),
                          repr  = "R")
}


#----gen_jw_mat()----------
  # Precomputes a matrix of Jaro-Winkler distances between words in the query and universe names.
  # It uses the skip matrix to reduce the word comparisons as follows:
    # If a name never appears in the skip matrix, it will not be compared to any other names.
    # But we still compare the words in all names that ever appear -> still much larger than necessary
  # Helper function for soft_TFIDF_pre
gen_jw_mat <- function(
  qry_names,
  univ_names,
  skip_mat,
  theta,
  jw_p) {


  ##### Find which (j,k) rows are TRUE in the sparse matrix
  idx <- which(skip_mat, arr.ind = TRUE)


  ##### Extracting the words from valid (j,k) pairs
  qry_names  <- qry_names[idx[, 1]]
  univ_names <- univ_names[idx[, 2]]


  ##### Collects all unique words that ever have a non-zero skip_mat entry
  qry_words  <- unique(unlist(qry_names, use.names = FALSE))
  univ_words <- unique(unlist(univ_names, use.names = FALSE))


  ##### Build a matrix of Jaro–Winkler distances for all these words
  jw_mat <- 1 - stringdistmatrix(
    qry_words,
    univ_words,
    method = "jw",
    p      = jw_p
  )

  ###### Apply threshold and add the dimension names
  jw_mat[jw_mat < theta] <- 0
  rownames(jw_mat) <- qry_words   # lookup by word string
  colnames(jw_mat) <- univ_words

  jw_mat
}


#----soft_tfidf_dist()----------
# Calculates the soft TF-IDF distances between the query and universe names.
# Only runs on name pairs that pass the name filter and are within the geographic distance threshold.
# Returns a sparse matrix of match scores.
soft_tfidf_dist <- function(
  qry_names,     # character vector of full query names
  qry_weights,   # list of per‐name weight vectors
  univ_names,    # character vector of full universe names
  univ_weights,  # list of per‐name universe weight vectors
  skip_mat,      # sparse matrix indicating which pairs pass filters
  theta,
  jw_p,
  s_min = 0
) {

  n_qry   <- length(qry_names)
  n_univ  <- length(univ_names)


  ##### Precomputing a dictionary of two words and their JW distance
      # Only generating once and then looking up the values
      # Giant matrix with the two words as row and column names
  jw_jk_mat <- gen_jw_mat(
    qry_names,
    univ_names,
    skip_mat,
    theta,
    jw_p
  )  

  # Saving the row and column names for each jw_jk_mat entry -> faster lookup because 
  # we can use these vectors to find the relative indices in the matrix
  rnames <- rownames(jw_jk_mat)
  cnames <- colnames(jw_jk_mat)


  ##### Looping through each query name
  cat("Matching", n_qry, "total names", "\n")

  # Initilaizing the vectors to store the match scores
  idx_i <- integer(0)   # row indices   (j)
  idx_j <- integer(0)   # col indices   (k)
  idx_x <- numeric(0)   # values        (similarity score)


  # -----------------------------------------
  # Outer loop over all query names
  # -----------------------------------------
  for (j in 1:n_qry) {
    if ((j %% 250) == 0) {
      cat("-----Matching name", j, "\n")
    }

    # Only iterating over the skip_mat columns that are true
    valid_ks <- which(skip_mat[j, ])
    if (length(valid_ks) == 0) {
      next  # No valid matches for this name
    }

    # Gets the word, weight, and length for the query name
    qry_name_j    <- qry_names[[j]]
    qry_weights_j <- qry_weights[[j]]
    num_words     <- length(qry_name_j)

    # Extracting the jw_jk_mat indices + the set of scores just for the query name
    row_idx_qry  <- fmatch(qry_name_j, rnames)
    qry_jw_block <- jw_jk_mat[row_idx_qry, , drop = FALSE]

    # initialize score matrix
    mscore <- matrix(0, nrow = num_words, ncol = length(valid_ks))

    # -----------------------------------------
    # Inner loop over all universe names that pass the skip_mat filter
    # -----------------------------------------
    for (t in seq_along(valid_ks)) {

      # Gets the jw_jk_mat column index and the universe weights for the current name
      k               <- valid_ks[t]
      univ_col_idx    <- fmatch(univ_names[[k]], cnames)
      univ_weights_k  <- univ_weights[[k]]

      # Retrieving the matrix of string distances between all words
        # This is a time-intensive step. Hence the pre-blocking + fast match based just on indicies
      univ_jw_scores  <- qry_jw_block[, univ_col_idx, drop = FALSE]

      # Looping through each word in the query name -> extracts the maximum JW distance for that word
      for (i in 1:num_words) {
        tmp     <- univ_jw_scores[i, ]
        top_idx <- which.max(tmp)
        mbar    <- tmp[top_idx]

        if (mbar >= theta) {
          mscore[i, t] <- mbar * univ_weights_k[top_idx]
        }
      }
    }

    # Sum over the word-level match scores using the Aj weights
    svec   <- qry_weights_j %*% mscore

    # zero out sufficiently small scores (to shrink the sparse matrix)
    s_keep <- which(svec >= s_min)

    # Collecting the indices and values for the sparse matrix
    if (length(s_keep)) {
      idx_i <- c(idx_i, rep.int(j, length(s_keep)))
      idx_j <- c(idx_j, valid_ks[s_keep])
      idx_x <- c(idx_x, svec[s_keep])
    }
  }


  ##### Create the sparse matrix with the collected indices and values
  stdidf_matrix <- sparseMatrix(
    i    = idx_i,
    j    = idx_j,
    x    = idx_x,
    dims = c(n_qry, n_univ),
    repr = "R"
  )

  stdidf_matrix
}



#----get_top_matches()----------
  # Select the highest-scoring universe records for each query record.
  # INPUT(s): canonical query/universe data.tables, score matrices, and
  #           original source ID names for final output column labels.
  # OUTPUT(s): data.table with original query ID and ranked universe IDs.
get_top_matches <- function(
  qry_dt,
  univ_dt,
  qry_id_var,
  univ_id_var,
  add_vars,
  tfidf_scores,
  geo_dists,
  d_max,
  beta,
  gamma,
  n_matches,
  univ_yr
) {
  
  ##### Preliminaries 
  n_qry  <- nrow(qry_dt)
  
  name        <- matrix(NA,  n_qry, n_matches)
  score       <- matrix(NaN, n_qry, n_matches)
  dist        <- matrix(NaN, n_qry, n_matches)
  univ_id_col <- matrix(NA,  n_qry, n_matches)
  

  ##### Looping through each query name and choosing the top matches 
  for (j in 1:n_qry) {

    # reverse the coding we had to use for sparseness (so everything starts at 0 again)
    dist_j      <- geo_dists[j, ] + d_max
 
    s_j         <- tfidf_scores[j, ]
    tot_score_j <- (1 - beta) * s_j + beta * (1 - (dist_j / d_max)^gamma)

    # Storing the potential matches + sorting by score      
    out_list <- data.table(
      name        = univ_dt$match_name,
      score       = tot_score_j,
      dist        = dist_j,
      univ_id_col = univ_dt$match_id
    )

    # Dropping rows with score == 0 + sorting based on score
    # Ties break on ascending universe ID (then name, in case of duplicate
    # IDs) so the kept matches do not depend on the universe file sort order
    out_list <- out_list[score != 0]
    setorder(out_list, -score, univ_id_col, name)


    # Keeping the top n_matches if they have non-zero scores
    n_keep <- min(n_matches, nrow(out_list))
    if (n_keep > 0) {
      idx <- seq_len(n_keep)
      name[j,         idx] <- out_list$name[idx]
      score[j,        idx] <- out_list$score[idx]
      dist[j,         idx] <- out_list$dist[idx]
      univ_id_col[j,  idx] <- out_list$univ_id_col[idx]
    }
  }

  # Naming the columns based on the score order
  colnames(name)        <- colnames(x = name,        do.NULL = FALSE, prefix = "name_univ")
  colnames(score)       <- colnames(x = score,       do.NULL = FALSE, prefix = "score")
  colnames(dist)        <- colnames(x = dist,        do.NULL = FALSE, prefix = "dist")
  colnames(univ_id_col) <- colnames(x = univ_id_col, do.NULL = FALSE, prefix = univ_id_var)
  
  # Create result data.table with original ID names
  match_dt <- data.table(
    name_qry = qry_dt$match_name,
    year_qry = qry_dt$year,
    year_univ = univ_yr,
    name,
    score,
    dist,
    univ_id_col
  )
  
  # Add query ID column with the configured source name.
  match_dt[, (qry_id_var) := qry_dt$match_id]
  
  # Add additional variables with _qry suffix
  for (var in add_vars) {
    match_dt[, (paste0(var, "_qry")) := qry_dt[[var]]]
  }
  
  match_dt
}
