# Compare match output files with reference files
# Target file: code/testing/compare_output.R

library(data.table)
library(glue)

##### Setup paths #####

# Define directories to compare
output_dir <- "C:/Users/sgyoung/Dropbox/Documents/Misc/Software/na_match/data/output/20260125_test_match_v3/matches"
reference_dir <- "C:/Users/sgyoung/Dropbox/Documents/Misc/Software/na_match/data/testing/20260125_matches"

##### Get file lists #####

# List all CSV files in both directories
output_files <- list.files(output_dir, pattern = "\\.csv$", full.names = FALSE)
reference_files <- list.files(reference_dir, pattern = "\\.csv$", full.names = FALSE)

cat(glue("Output directory has {length(output_files)} files\n"))
cat(glue("Reference directory has {length(reference_files)} files\n\n"))

# Find common files
common_files <- intersect(output_files, reference_files)
cat(glue("Found {length(common_files)} common files to compare\n\n"))

# Report files only in one directory or the other
only_output <- setdiff(output_files, reference_files)
only_reference <- setdiff(reference_files, output_files)

if (length(only_output) > 0) {
  cat("Files only in output directory:\n")
  cat(paste("  -", only_output, collapse = "\n"), "\n\n")
}

if (length(only_reference) > 0) {
  cat("Files only in reference directory:\n")
  cat(paste("  -", only_reference, collapse = "\n"), "\n\n")
}

##### Compare files #####

differences_found <- FALSE
diff_summary <- data.table()

for (file in common_files) {
  output_path <- file.path(output_dir, file)
  reference_path <- file.path(reference_dir, file)
  
  # Read both files
  dt_output <- fread(output_path)
  dt_reference <- fread(reference_path)
  
  # Check dimensions
  dim_match <- identical(dim(dt_output), dim(dt_reference))
  
  # Check column names
  cols_match <- identical(names(dt_output), names(dt_reference))
  
  # Check content (if dimensions and columns match)
  content_match <- FALSE
  if (dim_match && cols_match) {
    content_match <- identical(dt_output, dt_reference)
  }
  
  # If any differences, report them
  if (!dim_match || !cols_match || !content_match) {
    differences_found <- TRUE
    cat(glue("=== DIFFERENCES FOUND: {file} ===\n"))
    
    if (!dim_match) {
      cat(glue("  Dimensions differ:\n"))
      cat(glue("    Output:    {nrow(dt_output)} rows x {ncol(dt_output)} cols\n"))
      cat(glue("    Reference: {nrow(dt_reference)} rows x {ncol(dt_reference)} cols\n"))
    }
    
    if (!cols_match) {
      cat(glue("  Column names differ:\n"))
      only_output_cols <- setdiff(names(dt_output), names(dt_reference))
      only_reference_cols <- setdiff(names(dt_reference), names(dt_output))
      if (length(only_output_cols) > 0) {
        cat(glue("    Only in output: {paste(only_output_cols, collapse = ', ')}\n"))
      }
      if (length(only_reference_cols) > 0) {
        cat(glue("    Only in reference: {paste(only_reference_cols, collapse = ', ')}\n"))
      }
    }
    
    if (dim_match && cols_match && !content_match) {
      cat(glue("  Content differs (same dimensions and columns)\n"))
      
      # Find differing rows
      # Add row numbers for comparison
      dt_output[, row_num := .I]
      dt_reference[, row_num := .I]
      
      # Merge and compare
      setkeyv(dt_output, names(dt_output)[names(dt_output) != "row_num"])
      setkeyv(dt_reference, names(dt_reference)[names(dt_reference) != "row_num"])
      
      # Count rows that are different
      merged <- merge(dt_output, dt_reference, all = TRUE, suffixes = c("_output", "_reference"))
      n_diff_rows <- sum(is.na(merged$row_num_output) | is.na(merged$row_num_reference))
      
      cat(glue("    Approximately {n_diff_rows} rows differ\n"))
    }
    
    cat("\n")
    
    # Store summary
    diff_summary <- rbindlist(list(
      diff_summary,
      data.table(
        file = file,
        dim_match = dim_match,
        cols_match = cols_match,
        content_match = content_match,
        output_rows = nrow(dt_output),
        reference_rows = nrow(dt_reference),
        output_cols = ncol(dt_output),
        reference_cols = ncol(dt_reference)
      )
    ), fill = TRUE)
  }
}

##### Summary #####

if (!differences_found) {
  cat("*** NO DIFFERENCES FOUND ***\n")
  cat("All common files are identical!\n")
} else {
  cat("\n=== SUMMARY ===\n")
  cat(glue("{nrow(diff_summary)} file(s) with differences out of {length(common_files)} compared\n\n"))
  print(diff_summary)
}
