test_that("bounded windows preserve selector order and map storage rows once", {
  d <- withr::local_tempdir()
  f <- file.path(d, "probe_SpecCube.dat")
  z <- coordinate_cube(5, 6, 3)
  z[1, 1, ] <- c(-1, NA, 0)
  write_cube(z, f)
  p <- tivis_profile(f, list(row_order = "bottom_up", wavelengths = 501:503))
  expect_error(tivis_profile(f, list(width = 5, height = 6)), "dimension")
  expect_error(tivis_read_window(f, 1.1), "whole")
  expect_error(tivis_read_window(f, space = "display"), "row_order")
  w <- tivis_read_window(f, c(5, 2, 5), c(6, 1), c(3, 1), p, "display")
  expect_equal(w$data, z[c(1, 4, 1), c(6, 1), c(3, 1)])
  expect_equal(w$flags[1, 2, ], c(8, 2))
  expect_equal(w$bytes_read, 48)
  expect_equal(drop(p$transform %*% c(2, 0, 1)), c(2, 4, 1))
  expect_identical(dim(tivis_read_window(f, 5, 6, 3)$data), c(1L, 1L, 1L))
  expect_equal(tivis_read_window(f, 1, 1, 2)$flags[1], 1)
  expect_equal(sum(unlist(tivis_map_windows(f, function(w) length(w$data),
                                             tile = c(2, 4)))), length(z))
  p$width <- 4L
  expect_error(tivis_read_window(f, profile = p))
})

test_that("manifest keeps provenance, missing logs and contradictions", {
  d <- withr::local_tempdir()
  for (k in c("a", "b")) {
    write_cube(coordinate_cube(3, 4, 5), file.path(d, paste0(k, "_SpecCube.dat")))
  }
  f <- file.path(d, "a_meta.log")
  writeLines(c("[Camera]", "CamID=0012", "[Aufnahme]", 'Aufnahmemodus = "Reflektanz"',
               "[Fremdlichterkennung]", "Fremdlicht erkannt?=TRUE",
               "PixelmitFremdlicht=199"), f)
  m <- tivis_manifest(d)
  expect_length(unique(m$source_id), 1)
  expect_length(unique(m$occurrence_id), 2)
  expect_identical(m$unit, c("reflectance", "unknown"))
  expect_identical(m$ambient, c(TRUE, NA))
  expect_equal(m$metadata[[1]]$value[1], "0012")
  cat("PixelmitFremdlicht=0\n", file = f, append = TRUE)
  expect_identical(tivis_manifest(d)$log_status[1], "conflict")
})

test_that("ZIP callbacks keep identity and remove temporary members", {
  skip_if_not(nzchar(Sys.which("zip")))
  d <- withr::local_tempdir()
  withr::local_dir(d)
  f <- "probe_SpecCube.dat"
  write_cube(coordinate_cube(3, 5, 2), f)
  writeLines(c("[Camera]", "Exposure=90"), "probe_meta.log")
  utils::zip("probe.zip", c(f, "probe_meta.log"), flags = "-q")
  m <- tivis_manifest(d, archives = TRUE)
  expect_length(unique(m$source_id), 1)
  expect_length(unique(m$occurrence_id), 2)
  i <- which(!is.na(m$member))
  x <- tivis_with_record(m[i, ], function(path) {
    list(path = path, w = tivis_read_window(path, 3, 5, 2))
  })
  expect_equal(x$w$qc$exposure, 90)
  expect_false(file.exists(x$path))
  m$source_id[i] <- "changed"
  expect_error(tivis_with_record(m[i, ], identity), "Stale")
  expect_error(tivis_manifest(d, archives = TRUE, max_bytes = 12), "budget")
})

test_that("a matching cube digest cannot redirect a manifest occurrence", {
  d <- withr::local_tempdir()
  for (k in c("a", "b")) {
    write_cube(coordinate_cube(3, 4, 5), file.path(d, paste0(k, "_SpecCube.dat")))
  }
  m <- tivis_manifest(d)
  expect_identical(tivis_with_record(m[1L, ], identity), m$path[1L])
  m$path[1L] <- m$path[2L]
  expect_error(tivis_with_record(m[1L, ], identity), "occurrence")
  m$member[1L] <- "other"
  expect_error(tivis_with_record(m[1L, ], identity), "occurrence")
})

test_that("tile callbacks never combine successive versions of a log", {
  d <- withr::local_tempdir()
  f <- file.path(d, "tiny_SpecCube.dat")
  log <- file.path(d, "tiny_meta.log")
  write_cube(coordinate_cube(5, 6, 3), f)
  writeLines(c("[Camera]", "Exposure=9", "Other=A"), log)
  n <- 0L
  consume <- function(w) {
    n <<- n + 1L
    writeLines(c("[Camera]", "Exposure=9", "Other=B"), log)
    w$qc$exposure
  }
  expect_error(tivis_map_windows(f, consume, tile = c(2, 4)), "context")
  expect_equal(n, 1)
  expect_length(tivis_map_windows(f, function(w) NULL, tile = c(2, 4)), 6)
  expect_error(tivis_read_window(f, matrix(1)), "whole")
})
