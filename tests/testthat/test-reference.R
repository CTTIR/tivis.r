reference_fixture <- function(method = "scale") {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  sha <- function(f) digest::digest(file = f, algo = "sha256")
  protocol <- file.path(d, "protocol.txt")
  writeLines("Synthetic numerical test only", protocol)
  roles <- if (method == "pair") c("sample", "white", "dark") else "sample"
  paths <- stats::setNames(file.path(d, paste0(roles, "_SpecCube.dat")), roles)
  materials <- c(protocol = protocol)
  rows <- list()
  for (role in roles) {
    path <- paths[[role]]
    write_cube(coordinate_cube(3, 2, 4) + switch(role, sample = 0, white = 500, dark = -100), path)
    log <- sub("SpecCube.dat$", "meta.log", path)
    mode <- if (method == "pair") "RawLinear" else "Reflektanz"
    writeLines(c("[Camera]", 'CamID = "0001"', "Exposure = 8", "analoger Gain = 1",
      "digitaler Gain = 2", "[Fremdlichterkennung]", "Fremdlicht erkannt? = FALSE",
      "PixelmitFremdlicht = 0", "[Aufnahme]", paste0("Aufnahmemodus = ", mode)), log)
    qa <- file.path(d, paste0(role, ".bin"))
    writeBin(as.raw(seq_len(6) != match(role, roles)), qa)
    key <- if (role == "sample") "qa" else paste0(role, "_qa")
    materials[key] <- qa
    if (role != "sample") materials[role] <- path
    rows[[role]] <- data.frame(
      role = role, source_sha256 = sha(path), log_sha256 = sha(log),
      sensor_id = "0001", grid_id = "fixture-grid", response_id = "fixture-response",
      setup_id = "fixture-setup", integration_time_ms = 8, analog_gain = 1, digital_gain = 2,
      temperature_c = 20, protocol_sha256 = sha(protocol), method = method,
      signal = switch(method, axis = "native", scale = "reflectance", pair = "raw_linear"),
      scale = if (method == "scale") "0.01" else "none",
      scale_uncertainty = if (method == "scale") "0.001" else "none",
      qa_sha256 = sha(qa), wavelengths_nm = "501|506|511|516",
      uncertainty_nm = "0.1|0.2|0.1|0.3")
  }
  certificate <- file.path(d, "test.csv")
  list(path = paths[["sample"]], materials = materials, tab = do.call(rbind, rows),
       certificate = certificate, sha = sha)
}

bind_fixture <- function(x, tab = x$tab, materials = x$materials, profile = NULL) {
  utils::write.csv(tab, x$certificate, row.names = FALSE, quote = FALSE)
  tivis_reference(x$path, x$certificate, x$sha(x$certificate), materials, profile)
}

test_that("a reviewed scale binds a native read and its external QA", {
  x <- reference_fixture()
  p <- tivis_profile(x$path, list(row_order = "bottom_up"))
  ref <- bind_fixture(x, profile = p)
  expect_s3_class(ref, "tivis_reference")
  expect_equal(ref$roles$sample$integration_time_ms, 8)
  expect_equal(ref$scale, .01)
  expect_equal(ref$scale_uncertainty, .001)
  expect_equal(ref$profile$wavelengths, c(501, 506, 511, 516))
  expect_identical(tivis_verify_reference(x$path, ref, x$certificate, x$materials), ref)
  w <- tivis_read_reference(x$path, ref, x$certificate, x$materials,
                            c(3, 2, 3), 2:1, c(4, 2), "display")
  expect_equal(w$data, coordinate_cube(3, 2, 4)[c(1, 2, 1), 2:1, c(4, 2)])
  expect_equal(w$qa, matrix(c(TRUE, TRUE, TRUE, FALSE, TRUE, FALSE), 3))
  expect_equal(w$wavelengths, c(516, 506))
  expect_false(tivis_numeric_support(w)$calibrated)
  expect_null(tivis_numeric_support(w)$quality)
  expect_true(is.na(tivis_profile(x$path)$scale))
  ref$scale <- 1
  expect_error(tivis_verify_reference(x$path, ref, x$certificate, x$materials))
})

test_that("reference identities cannot be interchanged", {
  x <- reference_fixture()
  z <- bind_fixture(x)
  check <- function() tivis_verify_reference(x$path, z, x$certificate, x$materials)
  for (f in c(x$certificate, x$materials, x$path, sub("SpecCube.dat$", "meta.log", x$path))) {
    bytes <- readBin(f, "raw", n = file.size(f))
    writeBin(c(bytes, as.raw(1)), f)
    expect_error(check())
    writeBin(bytes, f)
    expect_identical(check(), z)
  }
  expect_error(tivis_reference(x$path, x$certificate, paste(rep("0", 64), collapse = ""),
                               x$materials))
  expect_error(bind_fixture(x, materials = c(x$materials, qa = x$path)))
  expect_error(bind_fixture(x, materials = x$materials["qa"]))
  expect_error(bind_fixture(x, profile = tivis_profile(x$path, list(scale = 2))))
  expect_error(bind_fixture(x, profile = tivis_profile(x$path, list(wavelengths = 1:4))))
})

test_that("axis alone is usable with incomplete evidence, never as scale", {
  x <- reference_fixture("axis")
  unlink(sub("SpecCube.dat$", "meta.log", x$path))
  x$tab$log_sha256 <- x$tab$qa_sha256 <- "none"
  x$materials <- x$materials["protocol"]
  ref <- bind_fixture(x)
  expect_equal(ref$qc$context, "missing")
  expect_true(is.na(ref$scale))
  w <- tivis_read_reference(x$path, ref, x$certificate, x$materials, 1, 1, 1)
  expect_null(w$qa)
  expect_equal(w$wavelengths, 501)
  expect_error(bind_fixture(x, transform(x$tab, scale = 2)))
})

test_that("scale requires a matching, clear acquisition and QA", {
  x <- reference_fixture()
  for (var in c("integration_time_ms", "analog_gain", "digital_gain", "sensor_id",
                "protocol_sha256", "grid_id", "setup_id", "response_id", "signal",
                "scale_uncertainty", "scale", "uncertainty_nm", "wavelengths_nm")) {
    tab <- x$tab
    tab[[var]] <- if (var %in% c("grid_id", "setup_id", "response_id")) "none" else "0"
    expect_error(bind_fixture(x, tab), info = var)
  }
  expect_error(bind_fixture(x, transform(x$tab, wavelengths_nm = "1|2|2|4")))
  expect_error(bind_fixture(x, transform(x$tab, uncertainty_nm = "1|2|0|4")))
  expect_error(bind_fixture(x, transform(x$tab, extra = 1)))
  expect_error(bind_fixture(x, rbind(x$tab, x$tab)))
  expect_error(bind_fixture(x, transform(x$tab, qa_sha256 = "none"), x$materials["protocol"]))
  for (bytes in list(1:6, c(1, 0), rep(1, 7))) {
    writeBin(as.raw(bytes), x$materials[["qa"]])
    expect_error(bind_fixture(x, transform(x$tab, qa_sha256 = x$sha(x$materials[["qa"]]))))
  }
  writeBin(as.raw(rep(1, 6)), x$materials[["qa"]])
  x$tab$qa_sha256 <- x$sha(x$materials[["qa"]])
  f <- sub("SpecCube.dat$", "meta.log", x$path)
  orig <- readLines(f)
  for (lines in list(sub("PixelmitFremdlicht = 0", "PixelmitFremdlicht = 1", orig),
                     c(orig, "broken"), c(orig, "[Camera]", "Exposure = 5"),
                     sub("Reflektanz", "Unknown", orig), orig[1:4])) {
    writeLines(lines, f)
    expect_error(bind_fixture(x, transform(x$tab, log_sha256 = x$sha(f))))
  }
})

test_that("raw pairs have matched roles, conditions and independent masks", {
  x <- reference_fixture("pair")
  z <- bind_fixture(x)
  expect_true(z$pair_ready)
  w <- tivis_read_reference(x$path, z, x$certificate, x$materials)
  expect_equal(w$white, w$data + 500)
  expect_equal(w$dark, w$data - 100)
  expect_identical(w$white_qa, matrix(1:6 != 2, 3))
  expect_identical(w$dark_qa, matrix(1:6 != 3, 3))
  for (var in c("sensor_id", "grid_id", "response_id", "setup_id", "integration_time_ms",
                "analog_gain", "digital_gain", "temperature_c", "signal", "wavelengths_nm")) {
    tab <- x$tab
    tab[[var]][2] <- "99"
    expect_error(bind_fixture(x, tab))
  }
  mat <- x$materials
  mat["dark"] <- mat["white"]
  tab <- x$tab
  tab$source_sha256[3] <- tab$source_sha256[2]
  expect_error(bind_fixture(x, tab, mat))
  x$tab$qa_sha256[3] <- "none"
  x$materials <- x$materials[names(x$materials) != "dark_qa"]
  expect_false(bind_fixture(x)$pair_ready)
  log <- sub("SpecCube.dat$", "meta.log", x$materials[["white"]])
  writeLines(sub("RawLinear", "Reflektanz", readLines(log)), log)
  x$tab$log_sha256[2] <- x$sha(log)
  expect_error(bind_fixture(x))
})

test_that("a certificate profile cannot silently skip revalidation", {
  x <- reference_fixture()
  z <- bind_fixture(x)
  expect_error(tivis_read_window(x$path, profile = z$profile), "tivis_read_reference")
  expect_error(tivis_manifest(dirname(x$path), profile = z$profile), "tivis_read_reference")
  expect_error(tivis_map_windows(x$path, identity, profile = z$profile), "tivis_read_reference")
})

test_that("another mode key or reflectance evidence blocks double correction", {
  x <- reference_fixture("pair")
  f <- sub("SpecCube.dat$", "meta.log", x$path)
  orig <- readLines(f)
  for (line in c("Aufnahmemodus=Reflektanz", "Signal=Reflectance",
                 "mode=Processed", "output=reflectance", "Unit=Radiance")) {
    writeLines(c(orig, "[Camera]", line), f)
    x$tab$log_sha256[1] <- x$sha(f)
    expect_error(bind_fixture(x), "reflectance")
  }
})

test_that("a missing linear mode limits pair use to inspection", {
  x <- reference_fixture("pair")
  log <- sub("SpecCube.dat$", "meta.log", x$path)
  orig <- readLines(log)
  writeLines(orig[!grepl("Aufnahmemodus", orig)], log)
  x$tab$log_sha256[1] <- x$sha(log)
  expect_false(bind_fixture(x)$pair_ready)
  writeLines(sub("PixelmitFremdlicht = 0", "PixelmitFremdlicht = 1", orig), log)
  x$tab$log_sha256[1] <- x$sha(log)
  expect_false(bind_fixture(x)$pair_ready)
  unlink(log)
  x$tab$log_sha256[1] <- "none"
  expect_false(bind_fixture(x)$pair_ready)
})

test_that("protocol, pair grids and certificate structure are independently checked", {
  x <- reference_fixture("pair")
  tab <- x$tab
  tab$protocol_sha256 <- tab$source_sha256[1]
  mat <- x$materials
  mat["protocol"] <- x$path
  expect_error(bind_fixture(x, tab, mat), "distinct protocol")
  write_cube(coordinate_cube(2, 3, 4), mat[["white"]])
  x$tab$source_sha256[2] <- x$sha(mat[["white"]])
  expect_error(bind_fixture(x), "grid differs")
  for (bad in list(charToRaw("unrecognised"), as.raw(0), as.raw(rep(1, 1024^2 + 1)))) {
    writeBin(bad, x$certificate)
    expect_error(tivis_reference(x$path, x$certificate, x$sha(x$certificate), x$materials))
  }
})

test_that("an audit identifies what is missing without relabelling samples", {
  x <- reference_fixture()
  a <- tivis_calibration_audit(x$path)
  expect_identical(a$source_sha256, x$sha(x$path))
  expect_identical(a$roles$mode, "reflectance")
  expect_true(a$roles$ambient_clear)
  expect_false(a$scale_ready || a$pair_ready || a$calibrated || a$axis_bound)
  expect_true("certificate_protocol" %in% a$missing)
  expect_error(tivis_calibration_audit(x$path, certificate = x$certificate))
  ref <- bind_fixture(x)
  audit <- function() tivis_calibration_audit(x$path, ref, x$certificate, x$materials)
  b <- audit()
  expect_true(b$axis_bound && b$scale_ready)
  expect_false(b$calibrated || b$pair_ready)
  expect_equal(b$qa_overlap, 5)
  expect_length(b$missing, 0)
  expect_identical(audit(), b)
  writeBin(as.raw(rep(1, 6)), x$materials[["qa"]])
  expect_error(audit(), "mismatch")
})

test_that("separate pair roles and joint QA support determine readiness", {
  x <- reference_fixture("pair")
  audit <- function() tivis_calibration_audit(x$path, bind_fixture(x), x$certificate, x$materials)
  a <- audit()
  expect_true(a$pair_ready && !a$scale_ready)
  expect_equal(a$qa_overlap, 3)
  expect_identical(a$roles$mode, rep("raw_linear", 3))
  white <- x$materials[["white_qa"]]
  writeBin(as.raw(c(1, 0, 0, 0, 0, 0)), white)
  x$tab$qa_sha256[2] <- x$sha(white)
  b <- audit()
  expect_false(b$pair_ready)
  expect_true("joint_qa_support" %in% b$missing)
  expect_false(bind_fixture(x)$pair_ready)
  log <- sub("SpecCube.dat$", "meta.log", x$materials[["dark"]])
  writeLines(sub("PixelmitFremdlicht = 0", "PixelmitFremdlicht = 4", readLines(log)), log)
  x$tab$log_sha256[3] <- x$sha(log)
  expect_true("dark.ambient_clear" %in% audit()$missing)
})

test_that("bare recordings accept pinned axes but never borrow adjacent logs", {
  x <- reference_fixture("axis")
  f <- file.path(dirname(x$path), "SpecCube.dat")
  file.copy(x$path, f)
  x$path <- f
  x$tab$log_sha256 <- "none"
  ref <- bind_fixture(x)
  z <- tivis_calibration_audit(f, ref, x$certificate, x$materials)
  expect_true(z$axis_bound)
  expect_false(z$roles$ambient_clear || z$calibrated || z$scale_ready)
  expect_true("sample.ambient_clear" %in% z$missing)
  expect_identical(z$roles$context, "missing")
  expect_equal(tivis_read_reference(f, ref, x$certificate, x$materials)$wavelengths,
               c(501, 506, 511, 516))
})

test_that("Absorbance log entries cannot be re-declared as linear or reflectance", {
  x <- reference_fixture("scale")
  log <- sub("SpecCube.dat$", "meta.log", x$path)
  writeLines(sub("Reflektanz", "Absorbance", readLines(log)), log)
  x$tab$log_sha256 <- x$sha(log)
  expect_identical(tivis_profile(x$path)$value_unit, "absorbance")
  expect_error(tivis_profile(x$path, list(value_unit = "reflectance")), "conflicts")
  expect_error(tivis_profile(x$path, list(value_unit = "raw_linear")), "conflicts")
  expect_error(bind_fixture(x), "reflectance")
  z <- tivis_calibration_audit(x$path)
  expect_true("linear_or_reflectance_export" %in% z$missing)
})
