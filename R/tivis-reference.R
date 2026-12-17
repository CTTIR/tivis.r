# External certificate format. Read the same bounded bytes that were hashed.
.tivis_cert_columns <- c(
  "role", "source_sha256", "log_sha256", "sensor_id", "grid_id",
  "response_id", "setup_id", "integration_time_ms", "analog_gain",
  "digital_gain", "temperature_c", "protocol_sha256", "method", "signal",
  "scale", "scale_uncertainty", "qa_sha256", "wavelengths_nm", "uncertainty_nm"
)

.tivis_pin <- function(path, pin, size = NULL) {
  if (!is.character(path) || length(path) != 1L || is.na(path) ||
      !file.exists(path) || dir.exists(path) || !isTRUE(file.size(path) > 0) ||
      !is.character(pin) || length(pin) != 1L || is.na(pin) ||
      !grepl("^[0-9a-f]{64}$", pin)) {
    cli::cli_abort("Expected an existing file and a lowercase SHA-256 pin.")
  }
  if (is.null(size)) {
    actual <- digest::digest(file = path, algo = "sha256")
  } else {
    if (file.size(path) != size) cli::cli_abort("Unexpected evidence length.")
    bytes <- readBin(path, "raw", n = size + 1)
    if (length(bytes) != size) cli::cli_abort("Evidence changed while reading.")
    actual <- digest::digest(bytes, algo = "sha256", serialize = FALSE)
  }
  if (!identical(actual, unname(pin))) cli::cli_abort("Evidence digest mismatch.")
  if (!is.null(size)) bytes
}

.tivis_certificate <- function(path, pin) {
  n <- file.size(path)
  if (!isTRUE(n <= 1024^2)) cli::cli_abort("Expected a certificate up to 1 MiB.")
  bytes <- .tivis_pin(path, pin, n)
  if (any(!as.integer(bytes) %in% c(10, 13, 32:126))) {
    cli::cli_abort("Expected an ASCII certificate.")
  }
  lines <- strsplit(rawToChar(bytes), "\r?\n")[[1L]]
  if (!length(lines) %in% c(2L, 4L)) cli::cli_abort("Invalid certificate rows.")
  # Restricted CSV permits simple quoted tokens but no escaped values,
  # embedded delimiters, comments, implicit missing values or type guessing.
  fields <- strsplit(lines, ",", fixed = TRUE)
  if (any(endsWith(lines, ",")) || any(lengths(fields) != length(.tivis_cert_columns))) {
    cli::cli_abort("Invalid certificate columns.")
  }
  tab <- do.call(rbind, fields)
  tab[] <- sub('^"([^"]+)"$', "\\1", tab)
  if (!identical(tab[1L, ], .tivis_cert_columns) ||
      any(!grepl("^[A-Za-z0-9_.:+|-]+$", tab))) {
    cli::cli_abort("Invalid certificate fields.")
  }
  colnames(tab) <- .tivis_cert_columns
  tab <- tab[-1L, , drop = FALSE]
  method <- tab[1L, "method"]
  roles <- if (method == "pair") c("sample", "white", "dark") else "sample"
  if (!method %in% c("axis", "scale", "pair") ||
      !identical(unname(tab[, "role"]), roles) || anyDuplicated(tab[, "source_sha256"]) ||
      any(tab[, "signal"] != switch(method, axis = "native", scale = "reflectance",
                                    pair = "raw_linear"))) {
    cli::cli_abort("Invalid method, signal or acquisition roles.")
  }
  common <- setdiff(colnames(tab), c("role", "source_sha256", "log_sha256", "qa_sha256"))
  if (any(apply(tab[, common, drop = FALSE], 2L, function(v) length(unique(v)) != 1L))) {
    cli::cli_abort("Reference conditions must agree for all acquisitions.")
  }
  as.data.frame(tab, stringsAsFactors = FALSE)
}

.tivis_decimal <- function(x, positive = TRUE) {
  ok <- grepl("^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$", x)
  if (!all(ok) || any(!is.finite(as.numeric(x))) || (positive && any(as.numeric(x) <= 0))) {
    cli::cli_abort("Invalid reference value or uncertainty.")
  }
  as.numeric(x)
}

.tivis_reference_role <- function(path, row, header, materials) {
  .tivis_reference_name(path)
  .tivis_pin(path, row$source_sha256)
  if (!identical(tivis_read_header(path), header)) cli::cli_abort("Reference grid differs.")
  log <- .tivis_log(.tivis_log_path(path))
  qc <- log$qc
  expected <- if (row$log_sha256 == "none") NA_character_ else row$log_sha256
  if (!identical(qc$log_sha256, expected) || qc$context %in% c("malformed", "conflict")) {
    cli::cli_abort("Metadata is stale, conflicting or malformed.")
  }
  # Exposure is compared only under the external protocol's unit declaration.
  # Raw gain settings are separate from physical detector gain.
  vars <- c("integration_time_ms", "analog_gain", "digital_gain", "temperature_c")
  for (key in vars) {
    if (row$method == "axis" && row[[key]] == "none") {
      row[[key]] <- NA_real_
    } else {
      row[[key]] <- .tivis_decimal(row[[key]], key != "temperature_c")
    }
  }
  if (isTRUE(row$temperature_c <= -273.15)) cli::cli_abort("Invalid temperature.")
  field <- function(section, key) {
    tab <- log$fields
    x <- tab$value[tab$section == section & tab$key == key]
    if (length(x)) .tivis_coerce(x[1])
  }
  camera <- list(sensor_id = field("Camera", "CamID"), integration_time_ms = qc$exposure,
                 analog_gain = field("Camera", "analoger Gain"),
                 digital_gain = field("Camera", "digitaler Gain"),
                 temperature_c = field("Camera", "Temperature"))
  for (key in names(camera)) {
    value <- camera[[key]]
    if (!is.null(value) && !is.na(value) && !is.na(row[[key]]) &&
        !identical(value, row[[key]])) cli::cli_abort("Camera settings conflict with evidence.")
  }
  mode <- field("Aufnahme", "Aufnahmemodus")
  if (row$method != "axis" && !is.null(log$fields)) {
    # Never allow a second mode field or explicit reflectance evidence
    # to be masked by a differently named section, case or key.
    tab <- log$fields
    candidates <- grepl("modus|mode|signal|unit|einheit", tab$key, ignore.case = TRUE)
    canonical <- tab$section == "Aufnahme" & tab$key == "Aufnahmemodus"
    reflectance <- any(grepl("reflectan|reflekta", c(tab$key, tab$value),
                             ignore.case = TRUE))
    if (any(candidates & !canonical) || (row$method == "pair" && reflectance)) {
      cli::cli_abort("Ambiguous signal mode or existing reflectance processing.")
    }
  }
  if (row$method == "scale" &&
      (qc$mode != "reflectance" || qc$context != "ambient_clear")) {
    cli::cli_abort("Scaling requires clear acquisition evidence and reflectance mode.")
  }
  if (row$method == "pair" && !is.null(mode) && !identical(mode, "RawLinear")) {
    cli::cli_abort("Only explicitly linear raw measurements may use white and dark references.")
  }
  qa <- NULL
  if (row$qa_sha256 != "none") {
    key <- if (row$role == "sample") "qa" else paste0(row$role, "_qa")
    size <- as.double(header$height) * header$width
    if (size > 64 * 1024^2) cli::cli_abort("QA exceeds 64 MiB.")
    bytes <- .tivis_pin(materials[[key]], row$qa_sha256, size)
    if (any(bytes > as.raw(1))) cli::cli_abort("QA bytes must be zero or one.")
    qa <- matrix(bytes == as.raw(1), nrow = header$height)
  }
  if (is.null(qa) && row$method == "scale") cli::cli_abort("Scaling requires external QA.")
  details <- as.list(row[c("role", "source_sha256", "sensor_id", "grid_id", "response_id",
                           "setup_id", vars, "signal", "protocol_sha256")])
  details$log_sha256 <- qc$log_sha256
  details$qa_sha256 <- if (is.null(qa)) NA_character_ else row$qa_sha256
  details$qc <- qc
  list(details = details, qa = qa, explicit_raw = identical(mode, "RawLinear"))
}

.tivis_bind <- function(path, certificate, certificate_sha256, materials, profile) {
  tab <- .tivis_certificate(certificate, certificate_sha256)
  row <- tab[1L, ]
  method <- row$method
  ids <- unlist(row[c("sensor_id", "response_id", "setup_id", "grid_id")])
  if (any(tolower(ids) %in% c("none", "na", "unknown", "null")) ||
      any(!grepl("^[[:alnum:]][[:alnum:]_.:-]*$", ids))) {
    cli::cli_abort("Missing sensor, grid, response or setup identity.")
  }
  h <- tivis_read_header(path)
  axis <- function(x) {
    a <- strsplit(x, "|", fixed = TRUE)[[1L]]
    if (length(a) != h$bands || endsWith(x, "|")) cli::cli_abort("Invalid spectral axis.")
    .tivis_decimal(a)
  }
  wavelength <- axis(row$wavelengths_nm)
  uncertainty <- axis(row$uncertainty_nm)
  declaration <- list(device = row$sensor_id, response_id = row$response_id,
                      wavelengths = wavelength)
  scale <- scale_uncertainty <- NA_real_
  if (method == "scale") {
    scale <- declaration$scale <- .tivis_decimal(row$scale)
    scale_uncertainty <- .tivis_decimal(row$scale_uncertainty)
    declaration$value_unit <- "reflectance"
  } else if (row$scale != "none" || row$scale_uncertainty != "none") {
    cli::cli_abort("Only the scale method accepts a multiplier.")
  }
  if (method == "pair") declaration$value_unit <- "raw_linear"
  qa_keys <- c("qa", "white_qa", "dark_qa")[which(tab$qa_sha256 != "none")]
  keys <- c("protocol", tab$role[-1L], qa_keys)
  if (!is.character(materials) || anyNA(materials) || anyDuplicated(names(materials)) ||
      !setequal(names(materials), keys)) cli::cli_abort("Supply exactly the named materials.")
  if (row$protocol_sha256 %in% c(tab$source_sha256, tab$log_sha256, tab$qa_sha256)) {
    cli::cli_abort("Provide distinct protocol evidence.")
  }
  .tivis_pin(materials[["protocol"]], row$protocol_sha256)
  paths <- c(sample = unname(path), materials[tab$role[-1L]])
  checks <- lapply(seq_len(nrow(tab)), function(i) {
    .tivis_reference_role(paths[[i]], tab[i, ], h, materials)
  })
  names(checks) <- tab$role
  roles <- lapply(checks, function(x) x$details)
  qc <- roles$sample$qc
  evidence <- lapply(declaration, function(x) paste0("certificate:", certificate_sha256))
  if (!is.null(profile)) {
    .tivis_validate_profile(profile, h, qc, if (!is.null(profile[["certificate_sha256"]])) {
      unname(certificate_sha256)
    })
    for (key in c("device", "response_id", "wavelengths", "scale", "value_unit")) {
      v <- profile[[key]]
      if (all(is.na(v)) || identical(v, "unknown") ||
          (key == "value_unit" && identical(v, qc$mode))) next
      if (!isTRUE(all.equal(v, declaration[[key]], tolerance = 0))) {
        cli::cli_abort("Profile conflicts with the certificate.")
      }
    }
    for (key in c("row_order", "version")) {
      if (profile[[key]] != "unknown") {
        declaration[[key]] <- profile[[key]]
        evidence[[key]] <- profile$evidence[[key]]
      }
    }
  }
  p <- .tivis_build_profile(h, declaration, evidence, qc)
  p$certificate_sha256 <- unname(certificate_sha256)
  p$id <- NULL
  p$id <- digest::digest(unclass(p), algo = "sha256", serializeVersion = 2L)
  pins <- c(protocol = row$protocol_sha256, stats::setNames(tab$source_sha256[-1L], tab$role[-1L]),
            stats::setNames(tab$qa_sha256[tab$qa_sha256 != "none"], qa_keys))
  ready <- method == "pair" && isTRUE(.tivis_overlap(checks) > 0) &&
    all(vapply(checks, function(z) {
      z$explicit_raw && z$details$qc$context == "ambient_clear"
    }, logical(1)))
  ref <- list(contract = "tivita-reference-v1", method = method, roles = roles, qc = qc,
              profile = p, source_sha256 = row$source_sha256, log_sha256 = qc$log_sha256,
              certificate_sha256 = unname(certificate_sha256), materials_sha256 = pins,
              scale = scale, scale_uncertainty = scale_uncertainty,
              uncertainty_nm = uncertainty, pair_ready = ready)
  ref$id <- digest::digest(ref, algo = "sha256", serializeVersion = 2L)
  list(reference = structure(ref, class = "tivis_reference"), checks = checks, paths = paths)
}

#' Bind a SpecCube to reviewed external evidence
#'
#' Pins one acquisition to a reviewed axis, reflectance multiplier or pair
#' of raw white and dark references. Obtain the expected SHA-256 through
#' an independent trusted channel. Review the protocol and its source
#' material before pinning. Content identity alone cannot authenticate
#' the issuer, establish traceability or verify a calibration experiment.
#'
#' @param path Sample file ending in `_SpecCube.dat` or named `SpecCube.dat`.
#'   Bare names require `log_sha256 = "none"` and support axis or pair
#'   inspection only. Retain the matching log for named files.
#' @param certificate Path to a restricted ASCII CSV of at most 1 MiB.
#' @param certificate_sha256 Independently retained lowercase SHA-256 hex.
#' @param materials Named character vector of file paths. Supply `protocol`
#'   and, for the pair method, `white` and `dark` SpecCube files. Supply
#'   `qa`, `white_qa` and `dark_qa` only for declared masks, as applicable.
#' @param profile Optional [tivis_profile()] with compatible geometry and
#'   declarations. Display reads require a declared row direction.
#' @param reference An unchanged result of `tivis_reference()`.
#' @param rows,cols,bands,space Selections as in [tivis_read_window()].
#' @return A private reference binding with exact digests, per-role
#'   acquisition details, profile, axis uncertainty, scale and scale
#'   uncertainty. Verification reconstructs it from disk. Reading verifies
#'   before and after the read and returns a native window with `reference`
#'   and `qa`. Paired reads include unscaled `white` and `dark` arrays and
#'   their `white_qa` and `dark_qa`. Masks are logical matrices or NULL.
#'   The reader never applies a calibration or fills device quality words.
#'   Bound profiles require this verified read path. Ordinary window reads
#'   and manifests refuse to reuse a bound profile without its evidence.
#' @details
#' Use one header with these column names in order and one row per role.
#' Tokens may be quoted. Use decimal points, no whitespace or empty
#' fields and the literal `none` only where allowed below.
#'
#' 1. `role`, `source_sha256`, `log_sha256`. Use `sample` first. The pair
#'    method adds `white` then `dark`. All cubes must have distinct hashes
#'    and matching dimensions. Pin the exact log bytes or use `none`
#'    for absence. A malformed or conflicting log prevents binding.
#' 2. `sensor_id`, `grid_id`, `response_id`, `setup_id`. Use stable identifiers
#'    starting with an alphanumeric character. Additional characters may
#'    include dot, colon, underscore and hyphen. Match CamID when present.
#' 3. `integration_time_ms`, `analog_gain`, `digital_gain`, `temperature_c`.
#'    Use positive time and gain settings and temperature in degrees Celsius.
#'    Only axis-only evidence allows `none` for unknown conditions. Supply
#'    exposure only if the external protocol documents the log number in
#'    milliseconds. The log itself does not establish that unit.
#' 4. `protocol_sha256`, `method`, `signal`. Pin an external document
#'    recording review, instrument, setup, response, timing, uncertainty,
#'    validity interval and QA procedure. Use `axis` with `native`, `scale`
#'    with `reflectance`, or `pair` with `raw_linear`. The latter explicitly
#'    attests linear uncorrected signals. A recorded mode must then equal
#'    `RawLinear` (an explicit protocol token). Never reinterpret or
#'    relabel a reflectance export as raw camera counts.
#' 5. `scale`, `scale_uncertainty`. For `scale` provide a positive multiplier
#'    to reflectance fraction and positive absolute standard uncertainty
#'    of that multiplier. The log must show reflectance and clear ambient
#'    evidence. Use `none` in both columns for other methods.
#' 6. `qa_sha256`. Pin one byte per storage pixel in column-major order
#'    (row fastest), 1 usable and 0 excluded. Maximum size is 64 MiB.
#'    Use `none` for absence. Scaling requires QA. Pair reads without
#'    three masks, three explicit linear modes and three clear contexts
#'    are inspection only.
#' 7. `wavelengths_nm`, `uncertainty_nm`. Each field is a pipe-separated
#'    vector in native band order. Supply strictly increasing positive
#'    band centres and positive standard uncertainties, both in nm.
#'
#' All fields except role and the three file-specific digests (cube,
#' log and QA) must agree exactly across roles. The `pair_ready` flag
#' requires at least one common QA pixel. Use [tivis_calibration_audit()]
#' to locate missing evidence. Check sensor linearity, saturation,
#' denominator support, target reflectance, alignment and uncertainty
#' downstream before calculating calibrated results. Use immutable files
#' during reads. Hashing large references twice trades speed for detection
#' of changes. Keep sensor identifiers and certificates private.
#'
#' @examples
#' # Demonstration with a synthetic axis. A real pin must come from review.
#' f <- tivis_example_file()
#' sha <- function(path) digest::digest(file = path, algo = "sha256")
#' protocol <- tempfile()
#' certificate <- tempfile()
#' writeLines("Synthetic axis example", protocol)
#' tab <- data.frame(
#'   role = "sample", source_sha256 = sha(f),
#'   log_sha256 = sha(sub("SpecCube.dat$", "meta.log", f)),
#'   sensor_id = "0000-00000", grid_id = "example", response_id = "fixture",
#'   setup_id = "test", integration_time_ms = "none", analog_gain = "none",
#'   digital_gain = "none", temperature_c = "none", protocol_sha256 = sha(protocol),
#'   method = "axis", signal = "native", scale = "none", scale_uncertainty = "none",
#'   qa_sha256 = "none", wavelengths_nm = paste(seq(502, 537, 5), collapse = "|"),
#'   uncertainty_nm = paste(rep(0.5, 8), collapse = "|"))
#' utils::write.csv(tab, certificate, row.names = FALSE)
#' files <- c(protocol = protocol)
#' ref <- tivis_reference(f, certificate, sha(certificate), files)
#' w <- tivis_read_reference(f, ref, certificate, files, 1:2, 1:3, c(2, 1))
#' w$wavelengths
#' unlink(c(protocol, certificate))
#' @export
tivis_reference <- function(path, certificate, certificate_sha256, materials = NULL,
                            profile = NULL) {
  .tivis_bind(path, certificate, certificate_sha256, materials, profile)$reference
}

.tivis_rebind <- function(path, reference, certificate, materials) {
  if (!inherits(reference, "tivis_reference")) cli::cli_abort("Expected a tivis_reference.")
  bound <- .tivis_bind(path, certificate, reference$certificate_sha256,
                       materials, reference$profile)
  if (!identical(reference, bound$reference)) cli::cli_abort("Changed reference binding.")
  bound
}

#' @rdname tivis_reference
#' @export
tivis_verify_reference <- function(path, reference, certificate, materials = NULL) {
  .tivis_rebind(path, reference, certificate, materials)$reference
}

#' @rdname tivis_reference
#' @export
tivis_read_reference <- function(path, reference, certificate, materials = NULL,
                                 rows = NULL, cols = NULL, bands = NULL,
                                 space = c("storage", "display")) {
  b <- .tivis_rebind(path, reference, certificate, materials)
  space <- match.arg(space)
  windows <- lapply(names(b$paths), function(role) {
    w <- .tivis_window(b$paths[[role]], rows, cols, bands, reference$profile, space,
                       reference$certificate_sha256)
    if (!identical(w$qc, reference$roles[[role]]$qc)) cli::cli_abort("Changed metadata.")
    w
  })
  w <- windows[[1L]]
  w$reference <- reference
  for (i in seq_along(windows)) {
    role <- names(b$paths)[i]
    if (i > 1L) w[[role]] <- windows[[i]]$data
    mask <- b$checks[[i]]$qa
    key <- if (i == 1L) "qa" else paste0(role, "_qa")
    w[key] <- list(if (!is.null(mask)) mask[w$source_rows, w$source_cols, drop = FALSE])
  }
  tivis_verify_reference(path, reference, certificate, materials)
  w
}
