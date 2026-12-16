test_that("support describes finite delivered samples, without invented quality", {
  d <- withr::local_tempdir()
  f <- file.path(d, "tiny_SpecCube.dat")
  z <- array(c(-1, 0, 3, 0.25, Inf, NaN, NA, -Inf), c(2, 2, 2))
  write_cube(z, f)
  p <- tivis_profile(f, list(row_order = "bottom_up", scale = 0.01))
  w <- tivis_read_window(f, c(2, 1, 2), 2:1, c(2, 1, 2), p, "display")
  result <- tivis_numeric_support(w)
  expect_identical(result$valid, is.finite(w$data))
  expect_identical(result$spatial, matrix(TRUE, 3, 2))
  expect_identical(result$basis, "finite_native")
  expect_null(result$quality)
  expect_false(result$calibrated)
  expect_identical(result$context, "missing")
  expect_identical(result$log_sha256, NA_character_)
  expect_identical(result$profile_id, p$id)
  expect_identical(result$qc, w$qc)
  expect_identical(dim(tivis_numeric_support(tivis_read_window(f, 1, 1, 1))$valid),
                   c(1L, 1L, 1L))
  expect_equal(w$data[, , 2], z[c(1, 2, 1), 2:1, 1])
  expect_error(tivis_numeric_support(list()), "window")
  w$data <- drop(w$data[1, , ])
  expect_error(tivis_numeric_support(w), "window")
})

test_that("ambient context is distinct from support and calibration", {
  d <- withr::local_tempdir()
  f <- file.path(d, "probe_SpecCube.dat")
  log <- file.path(d, "probe_meta.log")
  write_cube(array(c(-0.2, 1.2, 0, NA), c(2, 1, 2)), f)
  check <- function(lines, expected, blocked = FALSE) {
    writeLines(lines, log)
    w <- tivis_read_window(f)
    q <- tivis_numeric_support(w, expected_qc = w$qc)
    expect_identical(q$context, expected)
    expect_identical(q$log_sha256, digest::digest(file = log, algo = "sha256"))
    expect_identical(as.vector(q$valid),
                     c(rep(if (blocked) NA else TRUE, 3), FALSE))
    expect_false(q$calibrated)
    expect_null(q$quality)
  }
  ambient <- "[Fremdlichterkennung]"
  clear <- c(ambient, "Fremdlicht erkannt?=FALSE", "PixelmitFremdlicht=0")
  check(clear, "ambient_clear")
  check(c(ambient, "Fremdlicht erkannt?=TRUE"), "ambient_warning")
  check(c(ambient, "PixelmitFremdlicht=1"), "ambient_warning")
  check(c(ambient, "Fremdlicht erkannt?=FALSE", "PixelmitFremdlicht=1",
          "Grenzwert Pixelanzahl=100"), "ambient_warning")
  check(c("[Camera]", "Exposure=7,5"), "incomplete")
  check(c(ambient, "Fremdlicht erkannt?=FALSE"), "incomplete")
  check(c(clear, "PixelmitFremdlicht=1"), "conflict", TRUE)
  check(c(clear, "[Camera]", "Exposure=-1"), "malformed", TRUE)
  check(c(ambient, "PixelmitFremdlicht=1.5"), "malformed", TRUE)
  check(c(ambient, "Fremdlicht erkannt?=maybe"), "malformed", TRUE)
  check(c(ambient, 'Fremdlicht erkannt?="FALSE"'), "malformed", TRUE)
  check(c(clear, "not a key"), "malformed", TRUE)
  check(character(), "malformed", TRUE)
  writeBin(as.raw(c(1, 0, 2)), log)
  expect_error(tivis_read_window(f), "Binary")
})

test_that("a changed sidecar or window identity cannot silently reuse support", {
  d <- withr::local_tempdir()
  f <- file.path(d, "probe_SpecCube.dat")
  log <- file.path(d, "probe_meta.log")
  write_cube(coordinate_cube(2, 3, 4), f)
  writeLines(c("[Camera]", "Exposure=90", "Other=A"), log)
  w <- tivis_read_window(f)
  manifest <- tivis_manifest(d)
  stamp <- file.mtime(log)
  writeLines(c("[Camera]", "Exposure=90", "Other=B"), log)
  Sys.setFileTime(log, stamp)
  current <- tivis_read_window(f, profile = w$profile)
  expect_identical(w$qc$exposure, current$qc$exposure)
  expect_false(identical(current$qc$log_sha256, w$qc$log_sha256))
  expect_error(tivis_numeric_support(current, w$qc), "context")
  expect_error(tivis_with_record(manifest, identity), "metadata")
  suspect <- current
  suspect$qc$ambient <- TRUE
  expect_error(tivis_numeric_support(suspect), "context")
  suspect <- current
  suspect$qc <- w$qc
  expect_error(tivis_numeric_support(suspect), "context")
  suspect <- current
  suspect$profile$id <- paste0("0", suspect$profile$id)
  expect_error(tivis_numeric_support(suspect), "profile")
  unlink(log)
  expect_error(tivis_numeric_support(tivis_read_window(f), current$qc), "context")
})

test_that("logs cannot silently use an empty mode or a log-shaped directory", {
  d <- withr::local_tempdir()
  f <- file.path(d, "probe_SpecCube.dat")
  log <- file.path(d, "probe_meta.log")
  write_cube(coordinate_cube(2, 3, 4), f)
  for (x in c('""', '"Reflektanz', "", "1")) {
    writeLines(c("[Aufnahme]", paste0("Aufnahmemodus=", x)), log)
    w <- tivis_read_window(f)
    expect_identical(w$qc$context, "malformed")
    expect_true(all(is.na(tivis_numeric_support(w)$valid)))
  }
  writeLines(c("[Aufnahme]", "Aufnahmemodus=Unbekannt"), log)
  w <- tivis_read_window(f)
  expect_identical(w$qc$context, "incomplete")
  expect_identical(w$qc$mode, "unknown")
  expect_true(all(tivis_numeric_support(w)$valid))
  unlink(log)
  dir.create(log)
  expect_error(tivis_read_window(f), "directory")
})

test_that("support detects changes to coordinates, order and wavelength evidence", {
  f <- tivis_example_file()
  p <- tivis_profile(f, list(row_order = "bottom_up", wavelengths = seq(500, 535, 5)))
  w <- tivis_read_window(f, 1:3, 4:6, c(8, 2, 2), p, "display")
  expect_true(all(tivis_numeric_support(w)$valid))
  for (k in c("rows", "cols", "bands", "wavelengths", "source_rows", "source_cols")) {
    changed <- w
    changed[[k]] <- rev(w[[k]])
    expect_error(tivis_numeric_support(changed), "selection")
  }
  w$space <- "storage"
  expect_error(tivis_numeric_support(w), "selection")
  w$selection_id <- NULL
  expect_error(tivis_numeric_support(w), "selection")
})
