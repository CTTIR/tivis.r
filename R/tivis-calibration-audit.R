#' Audit the calibration evidence for one SpecCube
#'
#' Hash an immutable source and review its acquisition context. A bare
#' `SpecCube.dat` never inherits a neighbouring log. Explicit Absorbance
#' identifies an exported signal only. Its base and conversion history are
#' unknown. RawLinear alone cannot establish linearity. Ambient counts
#' describe the acquisition as a whole and cannot localise affected pixels.
#'
#' @param path Sample file ending in `_SpecCube.dat` or named `SpecCube.dat`.
#' @param reference Optional [tivis_reference()] binding. If supplied,
#'   all evidence is checked anew against its pins.
#' @param certificate,materials The certificate path and named file paths
#'   used to bind the reference. Omit both when inspecting an unbound file.
#' @return A private list with source SHA-256, header, evidence method,
#'   reference ID, per-role log context and QA counts, number of common QA
#'   pixels (`NA` when any mask is absent), binding checks and missing
#'   prerequisites. `scale_ready` or `pair_ready` requires nonempty QA
#'   support and evidence for the corresponding route. The list records
#'   `calibrated = FALSE` even when ready. This screen does not evaluate
#'   sample values, denominator support, saturation, registration, response
#'   curves, uncertainty or clinical validity. Retain the report digest
#'   independently to detect changes. A digest cannot authenticate the issuer.
#' @examples
#' a <- tivis_calibration_audit(tivis_example_file())
#' a$roles[c("role", "context", "mode", "qa_pixels")]
#' a$missing
#' @export
tivis_calibration_audit <- function(path, reference = NULL, certificate = NULL,
                                    materials = NULL) {
  header <- tivis_read_header(path)
  .tivis_reference_name(path)
  if (is.null(reference)) {
    if (!is.null(certificate) || !is.null(materials)) {
      cli::cli_abort("Bind a reviewed certificate with tivis_reference() before auditing it.")
    }
    source <- digest::digest(file = path, algo = "sha256")
    qc <- .tivis_log(.tivis_log_path(path))$qc
    checks <- list(sample = list(details = list(qc = qc)))
    method <- "none"
  } else {
    bound <- .tivis_rebind(path, reference, certificate, materials)
    source <- reference$source_sha256
    checks <- bound$checks
    method <- reference$method
  }
  roles <- do.call(rbind, lapply(names(checks), function(role) {
    z <- checks[[role]]
    qc <- z$details$qc
    data.frame(role = role, context = qc$context, log_sha256 = qc$log_sha256,
      ambient_clear = qc$context == "ambient_clear", mode = qc$mode,
      qa_pixels = if (is.null(z$qa)) NA_integer_ else sum(z$qa))
  }))
  overlap <- .tivis_overlap(checks)
  need <- function(what, flag) {
    if (any(flag)) paste(roles$role[flag], what, sep = ".")
  }
  missing <- c(
    if (method == "none") c("certificate_protocol", "axis_with_uncertainty"),
    if (method %in% c("none", "axis")) "scale_or_matched_pair",
    if (any(roles$mode == "absorbance")) "linear_or_reflectance_export",
    need("ambient_clear", !roles$ambient_clear),
    need("qa", is.na(roles$qa_pixels)),
    need("mode", roles$mode == "unknown"),
    if (isTRUE(overlap == 0)) "joint_qa_support")
  report <- list(source_sha256 = source, header = header, method = method,
    reference_id = reference$id, roles = roles, qa_overlap = overlap,
    axis_bound = !is.null(reference), scale_ready = method == "scale" && overlap > 0,
    pair_ready = isTRUE(reference$pair_ready), calibrated = FALSE,
    missing = as.character(missing))
  report$digest <- digest::digest(report, algo = "sha256", serializeVersion = 2L)
  report
}

.tivis_reference_name <- function(path) {
  if (!grepl("(^|_)SpecCube[.]dat$", basename(path))) {
    cli::cli_abort("Expected a SpecCube filename.")
  }
}

.tivis_overlap <- function(checks) {
  masks <- lapply(checks, function(z) z$qa)
  if (any(vapply(masks, is.null, logical(1)))) return(NA_integer_)
  sum(Reduce(`&`, masks))
}
