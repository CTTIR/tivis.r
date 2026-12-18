#' Locate gaps in native spectra and count affected region samples
#'
#' A band can have missing samples outside a region while every selected
#' spectrum is intact. Check this before calculating a regional spectrum.
#' The function preserves the chosen band order. Repeated coordinates
#' would weight some samples more than once and are rejected.
#'
#' @param window Unmodified window from [tivis_read_window()].
#' @param mask Logical matrix on exactly the rows and columns of this
#'   window in the same order. Supply a registered mask. A matching shape
#'   alone cannot verify registration. Only TRUE selects a pixel. NA
#'   denotes unknown membership. NULL selects the entire window.
#' @param expected_qc Optional acquisition record for [tivis_numeric_support()].
#' @return A list with a `bands` data frame giving counts for the window
#'   and its selected subset. For each band the valid, unknown and
#'   nonfinite counts sum to the corresponding number of pixels.
#'   `complete` is TRUE where all requested bands have native support,
#'   FALSE where any sample is nonfinite, and NA otherwise.
#'   `selected_complete` is NA outside the selected region. `membership`
#'   and `unknown_membership` retain missing decisions. The selection
#'   digest and context refer to the supplied window. No calibration,
#'   device quality or correction is inferred.
#' @examples
#' w <- tivis_read_window(tivis_example_file(), 1:4, 1:6, c(3, 1))
#' m <- matrix(TRUE, 4, 6)
#' m[1, ] <- FALSE
#' tivis_band_coverage(w, m)$bands
#' @export
tivis_band_coverage <- function(window, mask = NULL, expected_qc = NULL) {
  support <- tivis_numeric_support(window, expected_qc)
  if (anyDuplicated(window$rows) || anyDuplicated(window$cols) ||
      anyDuplicated(window$bands)) {
    cli::cli_abort("Use unique rows, columns and bands for coverage.")
  }
  nr <- nrow(window$data)
  nc <- ncol(window$data)
  if (is.null(mask)) mask <- matrix(TRUE, nr, nc)
  if (!is.matrix(mask) || !is.logical(mask) || is.object(mask) ||
      !identical(dim(mask), c(nr, nc))) {
    cli::cli_abort("Use a logical mask on the exact window grid.")
  }
  selected <- !is.na(mask) & mask
  complete <- matrix(TRUE, nr, nc)
  n <- length(window$bands)
  count <- matrix(0, n, 6L)
  for (j in seq_len(n)) {
    valid <- matrix(support$valid[, , j], nr, nc)
    complete <- complete & valid
    count[j, ] <- c(sum(valid, na.rm = TRUE), sum(is.na(valid)),
                     sum(!valid, na.rm = TRUE),
                     sum(valid[selected], na.rm = TRUE),
                     sum(is.na(valid[selected])),
                     sum(!valid[selected], na.rm = TRUE))
  }
  selected_complete <- complete
  selected_complete[!selected] <- NA
  bands <- data.frame(
    band = window$bands, pixels = length(mask), valid = count[, 1L],
    unknown = count[, 2L], nonfinite = count[, 3L], selected = sum(selected),
    selected_valid = count[, 4L], selected_unknown = count[, 5L],
    selected_nonfinite = count[, 6L], row.names = NULL
  )
  list(bands = bands, complete = complete, selected_complete = selected_complete,
       membership = mask, unknown_membership = sum(is.na(mask)),
       selection_id = window$selection_id, context_id = window$context_id,
       context = support$context, calibrated = FALSE)
}
