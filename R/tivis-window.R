#' Explicit SpecCube layout and bounded reads
#'
#' Only native big-endian SpecCube files are accepted. The affine matrix maps
#' zero-based storage pixel centres to zero-based display pixel centres.
#' With unknown row direction only storage reads are permitted. Arrays use
#' row, column, band order. Flags are additive bits (1 nonfinite, 2 negative,
#' 4 above one, 8 zero) in stored units. These are descriptive, not exclusions.
#' No implicit scaling, masking, registration, wavelength or time inference.
#'
#' @param header A file path or a validated [tivis_read_header()] result.
#' @param declaration Named list with optional width, height, bands,
#'   row_order (bottom_up or top_down), wavelengths (nm), value_unit, scale
#'   (positive multiplier), device, version and response_id.
#' @param evidence Named list of provenance labels for declared properties.
#' @param path SpecCube file.
#' @param rows,cols,bands One-based selectors. NULL selects the entire axis.
#' @param profile A profile from this function or NULL for undeclared storage.
#' @param space Requested coordinate convention.
#' @param FUN Callback receiving one window. Return small summaries to keep
#'   the iteration bounded.
#' @param tile Maximum rows and columns per tile.
#' @param ... Additional arguments to FUN.
#' @return A layout profile, a list of data, flags, source coordinates, QC
#'   and byte count (payload reads only), or a list of callback results.
#'   Window QC carries the acquisition context and log digest. The
#'   context_id binds the QC snapshot and profile for [tivis_numeric_support()].
#'   selection_id checks the coordinate convention, requested and source
#'   positions, and selected wavelengths. Neither digest covers the samples.
#'   Use immutable sources during a tiled walk. A change to the acquisition
#'   context between tiles aborts the walk before another callback.
#' @examples
#' path <- tivis_example_file()
#' profile <- tivis_profile(path, list(row_order = "bottom_up"))
#' tivis_read_window(path, 1, 1, 1, profile, "display")$data
#' @export
tivis_profile <- function(header, declaration = list(), evidence = list()) {
  qc <- .tivis_log(NULL)$qc
  if (is.character(header)) {
    qc <- .tivis_log(.tivis_log_path(header))$qc
    header <- tivis_read_header(header)
  }
  .tivis_build_profile(header, declaration, evidence, qc)
}

.tivis_build_profile <- function(header, declaration, evidence, qc) {
  fields <- c("width", "height", "bands")
  ok <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x) && x > 0
  if (!is.list(header) || !all(vapply(header[fields], ok, logical(1)))) {
    cli::cli_abort("Invalid header dimensions.")
  }
  dims <- unlist(header[fields], use.names = FALSE)
  if (any(dims != floor(dims)) || any(dims > .Machine$integer.max) ||
      !isTRUE(header$file_size == 12 + 4 * prod(dims))) {
    cli::cli_abort("Invalid header dimensions or length.")
  }
  keys <- c(fields, "row_order", "wavelengths", "value_unit", "scale",
            "device", "version", "response_id")
  for (x in list(declaration, evidence)) {
    if (!is.list(x) || (length(x) && (is.null(names(x)) ||
        anyDuplicated(names(x)) || !all(names(x) %in% keys)))) {
      cli::cli_abort("Invalid profile keys.")
    }
  }
  for (key in intersect(fields, names(declaration))) {
    if (!ok(declaration[[key]]) || !isTRUE(header[[key]] == declaration[[key]])) {
      cli::cli_abort("Profile dimension conflicts with header.")
    }
  }
  p <- header[fields]
  for (key in c("device", "version", "response_id", "row_order",
                "value_unit", "scale", "wavelengths")) {
    value <- declaration[[key]]
    label <- if (is.null(value)) "unavailable" else "caller_declared"
    if (!is.null(evidence[[key]])) {
      label <- evidence[[key]]
      if (is.null(value) || !is.character(label) || length(label) != 1L ||
          is.na(label) || !nzchar(label)) cli::cli_abort("Invalid evidence.")
    }
    if (key == "value_unit" && qc$mode != "unknown") {
      if (!is.null(value) && !identical(value, qc$mode)) {
        cli::cli_abort("Declared value unit conflicts with log.")
      }
      value <- qc$mode
      label <- "log"
    }
    if (key == "wavelengths") {
      if (!is.null(value) && (!is.numeric(value) || length(value) != p$bands ||
          any(!is.finite(value) | value <= 0) || any(diff(value) <= 0))) {
        cli::cli_abort("Expected one increasing positive wavelength per band.")
      }
      if (is.null(value)) value <- rep(NA_real_, p$bands)
    } else if (key == "scale") {
      if (is.null(value)) value <- NA_real_ else if (!ok(value)) {
        cli::cli_abort("Invalid scale.")
      }
    } else {
      if (is.null(value)) value <- "unknown"
      if (!is.character(value) || length(value) != 1L || is.na(value) ||
          !nzchar(value)) cli::cli_abort("Invalid profile value.")
    }
    p[[key]] <- value
    p$evidence[[key]] <- label
  }
  if (!p$row_order %in% c("unknown", "bottom_up", "top_down")) {
    cli::cli_abort("Invalid row_order.")
  }
  p$contract <- "tivita-layout-v1"
  p$transform <- switch(p$row_order, top_down = diag(3),
    bottom_up = rbind(c(1, 0, 0), c(0, -1, p$height - 1), c(0, 0, 1)))
  p$inverse <- p$transform
  p$id <- digest::digest(p, algo = "sha256", serializeVersion = 2L)
  structure(p, class = "tivis_profile")
}

.tivis_profile_id <- function(p) {
  if (!inherits(p, "tivis_profile") || !is.list(p)) cli::cli_abort("Invalid profile.")
  key <- p$id
  check <- unclass(p)
  check$id <- NULL
  if (!identical(key, digest::digest(check, algo = "sha256", serializeVersion = 2L))) {
    cli::cli_abort("Stale profile or dimension mismatch.")
  }
  key
}

.tivis_validate_profile <- function(p, h, qc, pin = NULL) {
  .tivis_profile_id(p)
  if (!identical(p[["certificate_sha256"]], pin)) {
    cli::cli_abort("Use tivis_read_reference() to verify a certificate-bound profile.")
  }
  if (!isTRUE(p$width == h$width && p$height == h$height && p$bands == h$bands)) {
    cli::cli_abort("Stale profile or dimension mismatch.")
  }
  if ((p$evidence$value_unit == "log" && p$value_unit != qc$mode) ||
      (qc$mode != "unknown" && !p$value_unit %in% c(qc$mode, "unknown"))) {
    cli::cli_abort("Source log and profile disagree.")
  }
  p
}

.tivis_axis <- function(x, n) {
  if (is.null(x)) return(seq_len(n))
  if (!is.numeric(x) || !is.null(dim(x)) || !length(x) || any(!is.finite(x) | x != floor(x) |
      x < 1 | x > n)) cli::cli_abort("Indices must be in-range whole numbers.")
  as.integer(x)
}

#' @rdname tivis_profile
#' @export
tivis_read_window <- function(path, rows = NULL, cols = NULL, bands = NULL,
                              profile = NULL, space = c("storage", "display")) {
  .tivis_window(path, rows, cols, bands, profile, match.arg(space))
}

.tivis_window <- function(path, rows, cols, bands, profile, space, pin = NULL) {
  h <- tivis_read_header(path)
  qc <- .tivis_log(.tivis_log_path(path))$qc
  if (is.null(profile)) profile <- .tivis_build_profile(h, list(), list(), qc)
  p <- .tivis_validate_profile(profile, h, qc, pin)
  rows <- .tivis_axis(rows, h$height)
  cols <- .tivis_axis(cols, h$width)
  bands <- .tivis_axis(bands, h$bands)
  sy <- rows
  if (space == "display") {
    if (p$row_order == "unknown") cli::cli_abort("Declare row_order for display.")
    if (p$row_order == "bottom_up") sy <- h$height - rows + 1L
  }
  sorted <- sort(unique(sy))
  runs <- split(sorted, cumsum(c(TRUE, diff(sorted) != 1L)))
  con <- file(path, "rb")
  on.exit(close(con))
  data <- array(0, c(length(sy), length(cols), length(bands)))
  bytes <- 0
  for (i in seq_along(cols)) {
    for (run in runs) {
      off <- 12 + 4 * ((cols[i] - 1) * h$height + run[1] - 1) * h$bands
      seek(con, where = off, origin = "start", rw = "read")
      n <- as.double(length(run)) * h$bands
      v <- readBin(con, "double", n = n, size = 4L, endian = "big")
      if (length(v) != n) cli::cli_abort("Truncated SpecCube window.")
      j <- which(sy >= run[1] & sy <= run[length(run)])
      data[j, i, ] <- t(matrix(v, h$bands)[bands, sy[j] - run[1] + 1L, drop = FALSE])
      bytes <- bytes + n * 4
    }
  }
  flags <- array(0L, dim(data))
  flags[data < 0] <- 2L
  flags[data > 1] <- 4L
  flags[data == 0] <- 8L
  flags[!is.finite(data)] <- 1L
  w <- list(data = data, rows = rows, cols = cols, bands = bands, space = space,
            source_rows = sy, source_cols = cols, wavelengths = p$wavelengths[bands],
            profile = p, flags = flags, qc = qc, bytes_read = bytes,
            context_id = .tivis_context_id(qc, p$id))
  w$selection_id <- .tivis_selection_id(w)
  w
}

#' @rdname tivis_profile
#' @export
tivis_map_windows <- function(path, FUN, tile = c(64L, 64L), bands = NULL,
                              profile = NULL, space = c("storage", "display"), ...) {
  h <- tivis_read_header(path)
  tile <- .tivis_axis(tile, .Machine$integer.max)
  if (length(tile) != 2L) cli::cli_abort("Expected two tile dimensions.")
  space <- match.arg(space)
  out <- list()
  context <- NULL
  for (y in seq(1, h$height, by = tile[1])) {
    for (x in seq(1, h$width, by = tile[2])) {
      w <- tivis_read_window(path, y:min(h$height, y + tile[1] - 1),
                             x:min(h$width, x + tile[2] - 1), bands, profile, space)
      if (is.null(context)) context <- w$context_id
      if (!identical(w$context_id, context)) {
        cli::cli_abort("Acquisition context changed between tiles.")
      }
      out[length(out) + 1L] <- list(FUN(w, ...))
    }
  }
  out
}
