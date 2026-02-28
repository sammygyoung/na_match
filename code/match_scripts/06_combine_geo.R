#######################################################################
# Function that combines all match files for a state and saves them as a csv 
#######################################################################

combine_geo <- function(st) {

  #### Generate match tasks for consistent file naming
  match_tasks <- gen_match_tasks(param$match_yr_st, param$match_yr_end, param$lags_leads)

  # looping through the weight placed on distance
  for (beta in param$beta_list) {

    beta_scale <- as.integer(round(beta * 100))
    
    # Initialize containers for each unique label
    unique_labels <- unique(match_tasks$labels)
    matches_by_label <- setNames(vector("list", length(unique_labels)), unique_labels)
    files_by_label <- setNames(vector("list", length(unique_labels)), unique_labels)

    # Loop through all match tasks
    for (i in seq_along(match_tasks$qry_yrs)) {
      qry_yr <- match_tasks$qry_yrs[i]
      univ_yr <- match_tasks$univ_yrs[i]
      save_label <- match_tasks$labels[i]

      filename <- glue("{files$top_match_ann}{st}_{qry_yr}_beta{beta_scale}{save_label}.rds")
      epath <- file.path(path$out_ann_matches, filename)

      ##### Appending together the match files for each year

      # Collecting file paths
      if (file.exists(epath)) {
        files_by_label[[save_label]] <- c(files_by_label[[save_label]], epath)    
      } else {
        cat(glue("Match file missing {filename}"), "\n")
      }
    }

    # Batch read and combine files for each label
    for (save_label in names(files_by_label)) {
      file_list <- files_by_label[[save_label]]

      if (length(file_list) > 0) {

        # Read all files at once and combine
        matches_by_label[[save_label]] <- rbindlist(
          lapply(file_list, readRDS),
          use.names = TRUE,
          fill = TRUE
        )
      }
    }

    # Save combined files for each lag/lead combination
    for (save_label in names(matches_by_label)) {

      if (!is.null(matches_by_label[[save_label]]) && nrow(matches_by_label[[save_label]]) > 0) {

        file_name <- file.path(path$out_matches, glue("{files$final_matches}{st}_beta{beta_scale}{save_label}.csv"))

        fwrite(
          matches_by_label[[save_label]],
          file_name,
          na = "",
          logical01 = TRUE
        )
      }
    }
  }

  cat(glue("Combined matches for state: {st}"), "\n")
}