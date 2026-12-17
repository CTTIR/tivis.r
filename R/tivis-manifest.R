.tivis_log_path <- function(path) {
  if (grepl("_SpecCube[.]dat$", path)) sub("_SpecCube[.]dat$", "_meta.log", path)
}

.tivis_log <- function(path) {
  qc <- list(ambient = NA, ambient_pixels = NA_real_, exposure = NA_real_,
             mode = "unknown", log_status = "missing",
             context = "missing", log_sha256 = NA_character_,
             count_threshold = NA_real_, intensity_threshold = NA_real_)
  out <- list(qc = qc, fields = NULL)
  if (is.null(path) || !file.exists(path)) return(out)
  if (dir.exists(path)) cli::cli_abort("A directory cannot be an acquisition log.")
  size <- file.size(path)
  if (!is.finite(size) || size > 8 * 1024^2) cli::cli_abort("Metadata exceeds 8 MiB.")
  bytes <- readBin(path, "raw", n = size + 1L)
  if (length(bytes) != size) cli::cli_abort("Metadata changed while reading.")
  if (any(bytes == as.raw(0))) cli::cli_abort("Binary metadata.")
  qc$log_sha256 <- digest::digest(bytes, algo = "sha256", serialize = FALSE)
  input <- rawConnection(bytes)
  on.exit(close(input))
  lines <- .decode_log_lines(readLines(input, warn = FALSE))
  malformed <- FALSE
  section <- "general"
  fields <- list()
  for (i in seq_along(lines)) {
    s <- trimws(lines[i])
    if (grepl("^\\[.*\\]$", s)) {
      section <- trimws(substr(s, 2, nchar(s) - 1))
      if (!nzchar(section)) malformed <- TRUE
    } else if (grepl("^[^#;=][^=]*=", s) && !startsWith(s, "[")) {
      key <- trimws(sub("=.*", "", s))
      fields[[length(fields) + 1L]] <- data.frame(
        line = i, section = section, key = key, value = trimws(sub("^[^=]*=", "", s)))
    } else if (nzchar(s) && !grepl("^[#;]", s)) {
      malformed <- TRUE
    }
  }
  tab <- if (length(fields)) do.call(rbind, fields) else
    data.frame(line = integer(), section = character(), key = character(), value = character())
  attr(tab, "source_bytes") <- bytes
  key <- paste(tab$section, tab$key, sep = "\r")
  conflict <- any(vapply(split(tab$value, key), function(v) length(unique(v)) > 1L,
                         logical(1)))
  qc$log_status <- if (conflict) "conflict" else if (nrow(tab)) "matched" else "empty"
  if (!conflict) {
    get <- function(section, key, type) {
      x <- tab$value[tab$section == section & tab$key == key]
      if (!length(x)) return(if (type == "logical") NA else NA_real_)
      v <- .tivis_coerce(x[1])
      if (type == "logical" && is.logical(v)) return(v)
      if (type != "logical" && is.numeric(v) && is.finite(v) && v >= 0 &&
          (type != "count" || v == floor(v)) &&
          (type != "exposure" || v > 0)) return(v)
      malformed <<- TRUE
      if (type == "logical") NA else NA_real_
    }
    ambient <- "Fremdlichterkennung"
    qc$ambient <- get(ambient, "Fremdlicht erkannt?", "logical")
    qc$ambient_pixels <- get(ambient, "PixelmitFremdlicht", "count")
    qc$count_threshold <- get(ambient, "Grenzwert Pixelanzahl", "count")
    qc$intensity_threshold <- get(ambient, "Intensity Grenzwert", "numeric")
    qc$exposure <- get("Camera", "Exposure", "exposure")
    mode <- tab$value[tab$section == "Aufnahme" & tab$key == "Aufnahmemodus"]
    if (length(mode)) {
      value <- .tivis_coerce(mode[1])
      if (!is.character(value) || !nzchar(trimws(value)) ||
          grepl('"', value, fixed = TRUE)) {
        malformed <- TRUE
      } else if (identical(value, "Reflektanz")) {
        qc$mode <- "reflectance"
      } else if (identical(value, "Absorbance")) {
        qc$mode <- "absorbance"
      } else if (identical(value, "RawLinear")) {
        qc$mode <- "raw_linear"
      }
    }
  }
  # This is an acquisition-level precaution. The reported counts do not
  # identify individual pixels or establish the vendor threshold rule.
  qc$context <- if (conflict) {
    "conflict"
  } else if (malformed || !nrow(tab)) {
    "malformed"
  } else if (isTRUE(qc$ambient) || isTRUE(qc$ambient_pixels > 0)) {
    "ambient_warning"
  } else if (identical(qc$ambient, FALSE) && isTRUE(qc$ambient_pixels == 0)) {
    "ambient_clear"
  } else {
    "incomplete"
  }
  list(qc = qc, fields = tab)
}

# Copy to a fixed private temporary basename, never an archive-controlled path.
.tivis_member <- function(zip, name, size, dst, limit) {
  if (!is.finite(size) || size < 0 || size > limit) {
    cli::cli_abort("Archive member exceeds the extraction budget.")
  }
  src <- unz(zip, name, "rb")
  on.exit(close(src))
  target <- file(dst, "wb")
  on.exit(close(target), add = TRUE)
  left <- size
  while (left > 0) {
    data <- readBin(src, "raw", n = min(left, 1024^2))
    if (!length(data)) cli::cli_abort("Truncated member.")
    writeBin(data, target)
    left <- left - length(data)
  }
  if (length(readBin(src, "raw", n = 1))) cli::cli_abort("Member length mismatch.")
}

.tivis_stage <- function(archive, member, table, FUN, limit) {
  d <- tempfile("tivis-")
  if (!dir.create(d, mode = "0700")) cli::cli_abort("Cannot create private workspace.")
  on.exit(unlink(d, recursive = TRUE))
  path <- file.path(d, if (basename(member) == "SpecCube.dat") "SpecCube.dat" else "probe_SpecCube.dat")
  .tivis_member(archive, member, table$Length[match(member, table$Name)], path, limit)
  log <- .tivis_log_path(member)
  if (!is.null(log) && log %in% table$Name) {
    .tivis_member(archive, log, table$Length[match(log, table$Name)],
                  .tivis_log_path(path), 8 * 1024^2)
  }
  FUN(path)
}

.tivis_zip <- function(path) {
  table <- utils::unzip(path, list = TRUE)
  if (anyDuplicated(table$Name) ||
      any(grepl("(^/|^.:|(^|/)\\.\\.(/|$))", table$Name)) ||
      any(grepl("\\", table$Name, fixed = TRUE))) {
    cli::cli_abort("Unsafe or duplicate archive paths.")
  }
  table
}

#' Inspect recording occurrences and associated TIVITA files
#'
#' Source identity is a SHA-256 digest of the cube. Occurrence identity
#' also covers location. Exact-stem associations do not prove registration.
#' The manifest is private. Paths, timestamps and original log bytes must
#' be redacted before sharing. A timestamp has no assumed time zone.
#'
#' @param root Directory to inspect recursively.
#' @param archives Inspect ZIP files one member at a time in private temporary
#'   storage. Only cubes and exact matching logs are staged.
#' @param profile Optional profile to verify against each recording.
#' @param max_bytes Maximum uncompressed bytes per staged cube.
#' @param record A single row from the manifest.
#' @param FUN A function accepting a checked local file path. Archive paths
#'   exist only during the call.
#' @param ... Additional arguments passed to FUN.
#' @return A data frame of occurrences with list columns for private metadata
#'   and named assets. The unmatched_logs attribute contains orphan log names.
#'   The context and log_sha256 columns record [tivis_numeric_support()]
#'   evidence. The callback also verifies the log digest when this column
#'   is present. Rebuild older manifests to enable this check.
#'   The callback form returns the result of FUN. If present, the occurrence
#'   digest must match the path, member and source before the callback.
#'   Rebuild the manifest after moving a file.
#' @export
tivis_manifest <- function(root, archives = FALSE, profile = NULL, max_bytes = 1024^3) {
  if (!dir.exists(root)) cli::cli_abort("Expected a directory.")
  root <- normalizePath(root, winslash = "/")
  files <- list.files(root, recursive = TRUE, full.names = TRUE)
  entries <- list()
  orphans <- character()
  inspect <- function(x) {
    h <- tivis_read_header(x)
    log <- .tivis_log(.tivis_log_path(x))
    if (!is.null(profile)) .tivis_validate_profile(profile, h, log$qc)
    list(header = h, source = digest::digest(file = x, algo = "sha256"), log = log)
  }
  for (archive in c("", if (archives) files[grepl("[.]zip$", files, ignore.case = TRUE)])) {
    zipped <- nzchar(archive)
    if (zipped) table <- .tivis_zip(archive)
    paths <- if (zipped) table$Name else files
    cubes <- paths[grepl("(^|_)SpecCube[.]dat$", basename(paths))]
    extra <- setdiff(paths[grepl("_meta[.]log$", paths)],
                     sub("_SpecCube[.]dat$", "_meta.log", cubes))
    if (length(extra)) orphans <- c(orphans, if (zipped) paste(archive, extra, sep = "#") else extra)
    for (x in cubes) {
      result <- if (zipped) .tivis_stage(archive, x, table, inspect, max_bytes) else inspect(x)
      h <- result$header
      qc <- result$log$qc
      name <- basename(x)
      stamp <- if (grepl("^[0-9]{4}(_[0-9]{2}){5}_", name)) substr(name, 1, 19) else NA_character_
      prefix <- sub("SpecCube[.]dat$", "", x)
      assets <- if (name == "SpecCube.dat") character() else setdiff(paths[startsWith(paths, prefix)], x)
      names(assets) <- substring(assets, nchar(prefix) + 1L)
      entries[[length(entries) + 1L]] <- data.frame(
        path = if (zipped) archive else x, member = if (zipped) x else NA_character_,
        source_id = result$source,
        occurrence_id = digest::digest(list(archive, x, result$source), algo = "sha256"),
        width = h$width, height = h$height, bands = h$bands, timestamp_raw = stamp,
        timezone = NA_character_, unit = qc$mode, log_status = qc$log_status,
        context = qc$context, log_sha256 = qc$log_sha256,
        ambient = qc$ambient, ambient_pixels = qc$ambient_pixels,
        exposure = qc$exposure, count_threshold = qc$count_threshold,
        intensity_threshold = qc$intensity_threshold,
        metadata = I(list(result$log$fields)), assets = I(list(assets)))
    }
  }
  ans <- if (length(entries)) do.call(rbind, entries) else data.frame()
  attr(ans, "unmatched_logs") <- orphans
  ans
}

#' @rdname tivis_manifest
#' @export
tivis_with_record <- function(record, FUN, ..., max_bytes = 1024^3) {
  if (!is.data.frame(record) || nrow(record) != 1L ||
      !all(c("path", "member", "source_id") %in% names(record))) {
    cli::cli_abort("Expected one manifest row.")
  }
  if ("occurrence_id" %in% names(record)) {
    key <- if (is.na(record$member)) {
      list("", record$path, record$source_id)
    } else {
      list(record$path, record$member, record$source_id)
    }
    if (!identical(digest::digest(key, algo = "sha256"), record$occurrence_id)) {
      cli::cli_abort("Stale occurrence digest. Rebuild the manifest.")
    }
  }
  checked <- function(path) {
    if (!identical(digest::digest(file = path, algo = "sha256"), record$source_id)) {
      cli::cli_abort("Stale source digest.")
    }
    if ("log_sha256" %in% names(record) &&
        !identical(.tivis_log(.tivis_log_path(path))$qc$log_sha256, record$log_sha256)) {
      cli::cli_abort("Stale metadata digest.")
    }
    FUN(path, ...)
  }
  if (is.na(record$member)) return(checked(record$path))
  table <- .tivis_zip(record$path)
  .tivis_stage(record$path, record$member, table, checked, max_bytes)
}
