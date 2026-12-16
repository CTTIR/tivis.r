# Sign the small interpretation record, never the signal array. The cube
# digest is a separate responsibility of a manifest or open reader.
.tivis_context_id <- function(qc, profile_id) {
  digest::digest(list(qc, profile_id), algo = "sha256", serializeVersion = 2L)
}

.tivis_selection_id <- function(window) {
  key <- c("context_id", "rows", "cols", "bands", "space",
           "source_rows", "source_cols", "wavelengths")
  digest::digest(window[key], algo = "sha256", serializeVersion = 2L)
}

#' Numeric support for a native SpecCube window
#'
#' Reports the support of stored samples independently of radiometric
#' calibration, physiological validity and device quality. A successful read
#' delivers every selected pixel. The SpecCube payload contains no separate
#' per-pixel quality plane. Keep its absence explicit.
#'
#' @param window An unmodified result of [tivis_read_window()].
#' @param expected_qc Optional complete `qc` list retained from a previous
#'   read of the same acquisition. Changes, including different log bytes
#'   with unchanged parsed fields, abort the comparison.
#' @return A list with `valid` in row, column, band order and `spatial`
#'   in row, column order. The latter records delivered positions only.
#'   `quality` is NULL, `basis` is `"finite_native"`, and `calibrated` is
#'   FALSE. The result also includes `context`, `qc`, `profile_id` and
#'   `log_sha256` (NA without a log).
#' @details
#' Nonfinite samples are always FALSE. Finite samples, including negative,
#' zero and above-one values, are TRUE unless the log is `malformed` or
#' in `conflict`, in which case they are NA. Preserve the window's native
#' values and descriptive flags. No clipping or physical conversion occurs.
#'
#' A positive ambient count or detector flag gives `ambient_warning`.
#' `ambient_clear` requires a negative flag and an explicit zero count.
#' Absent logs are `missing`. Records without decisive ambient evidence are
#' `incomplete`. These states describe the acquisition, never individual
#' affected pixels. No quality, exposure unit or calibration is inferred.
#' The optional comparison checks the supplied snapshots. Read a fresh
#' window to detect subsequent changes on disk. A selection digest guards
#' against accidental changes to coordinates and wavelengths. Re-read
#' windows created before this field was added.
#' @examples
#' f <- tivis_example_file()
#' first <- tivis_read_window(f, 1:2, 1:3, 1:2)
#' support <- tivis_numeric_support(first)
#' table(support$valid, useNA = "always")
#' second <- tivis_read_window(f, 3:4, 1:3, 1:2)
#' tivis_numeric_support(second, expected_qc = first$qc)$context
#' @export
tivis_numeric_support <- function(window, expected_qc = NULL) {
  if (!is.list(window) || anyDuplicated(names(window)) ||
      !all(c("data", "flags", "rows", "cols", "bands", "qc", "profile",
             "context_id") %in% names(window)) ||
      !is.numeric(window$data) || length(dim(window$data)) != 3L ||
      any(dim(window$data) < 1L) ||
      !identical(dim(window$data), dim(window$flags)) ||
      !identical(dim(window$data),
                 c(length(window$rows), length(window$cols), length(window$bands)))) {
    cli::cli_abort("Expected an unmodified native window from tivis_read_window().")
  }
  p <- window$profile
  qc <- window$qc
  .tivis_profile_id(p)
  if (!is.list(qc) || !is.character(qc$context) || length(qc$context) != 1L ||
      !qc$context %in% c("ambient_warning", "ambient_clear", "missing",
                         "incomplete", "conflict", "malformed") ||
      !identical(window$context_id, .tivis_context_id(qc, p$id)) ||
      (!is.null(expected_qc) && !identical(qc, expected_qc))) {
    cli::cli_abort("Missing or changed acquisition context. Read a fresh window.")
  }
  if (!identical(window[["selection_id"]], .tivis_selection_id(window))) {
    cli::cli_abort("Missing or changed window selection. Read a fresh window.")
  }
  valid <- is.finite(window$data)
  if (qc$context %in% c("conflict", "malformed")) valid[valid] <- NA
  list(valid = valid, spatial = matrix(TRUE, nrow(valid), ncol(valid)),
       quality = NULL, basis = "finite_native", context = qc$context, qc = qc,
       profile_id = p$id, log_sha256 = qc$log_sha256, calibrated = FALSE)
}
