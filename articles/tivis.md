# Reading TIVITA recordings with tivis.r

![tivis.r logo](figures/logo.svg)![tivis.r logo](figures/logo-dark.svg)

The Zenodo DOI `10.5281/zenodo.21889970` is reserved for `tivis.r` and
will resolve after publication.

**CTTIR · Hyperspectral imaging** ·
[tivis.r](https://github.com/CTTIR/tivis.r) ·
[Suite](https://github.com/CTTIR/hyperloom)

For the comparison of two regions, first read a small scan and verify
the order of its coordinates. The bundled recording supports three
exercises on region selection, tiled reads and independent quality
evidence.

The Diaspective Vision TIVITA Suite writes each capture as a directory
containing a binary `*_SpecCube.dat` cube, a `*_meta.log` acquisition
record, and a set of PNG parameter maps the Suite computed itself.
`tivis.r` reads all three. It needs no vendor SDK and contains no
compiled code, which is the main practical difference from its Cubert
counterpart, `cuvis.r`.

All examples use the small recording supplied with the package and can
be run without access to clinical data.

``` r

f <- tivis_example_file()
basename(f)
#> [1] "example_SpecCube.dat"
```

## Inspecting before reading

A full TIVITA cube is roughly 123 MB. For an initial survey of the
archive, the samples are rarely required. Reading the header alone
requires a 12-byte read irrespective of file size.

``` r

tivis_read_header(f)
#> $width
#> [1] 16
#> 
#> $height
#> [1] 12
#> 
#> $bands
#> [1] 8
#> 
#> $n_values
#> [1] 1536
#> 
#> $file_size
#> [1] 6156
```

The header specifies `width`, `height` and `bands` in the order
`(width, height, bands)`. In the returned array, the dimensions are
ordered as `(rows, cols, bands)`, with height first, in accordance with
the convention used by `hyperspectR::hsi_cube()`.

## Read a bounded window

Choose rows, columns and native band positions explicitly. This example
keeps the third dimension even when a selection contains a single band.

``` r

part <- tivis_read_window(f, rows = 1:2, cols = 1:3, bands = 4L)
dim(part$data)
#> [1] 2 3 1
part$wavelengths
#> [1] NA
part$profile$evidence$wavelengths
#> [1] "unavailable"
```

The header alone cannot establish a wavelength. For the bundled example,
declare the nominal axis explicitly and compare the same native samples.

``` r

profile <- tivis_profile(f, list(wavelengths = seq(500, 535, 5)))
known <- tivis_read_window(f, 1:2, 1:3, 4L, profile = profile)
known$wavelengths
#> [1] 515
identical(part$data, known$data)
#> [1] TRUE
```

## Keep sample support separate from acquisition quality

Use the full QC record to check a second read. The log digest covers its
original bytes, including fields outside the parsed summary. A new log,
a missing previous log or changed content requires rechecking the
source. The profile digest and log digest have distinct roles. Neither
identifies the cube payload. Use a fresh
[`tivis_manifest()`](https://cttir.github.io/tivis.r/reference/tivis_manifest.md)
for file identity.

``` r

evidence <- tivis_numeric_support(part)
evidence$context
#> [1] "ambient_clear"
evidence$qc$mode
#> [1] "reflectance"
table(evidence$valid, useNA = "always")
#> 
#> TRUE <NA> 
#>    6    0
next_part <- tivis_read_window(f, 3:4, 1:3, 4L)
next_support <- tivis_numeric_support(next_part, expected_qc = evidence$qc)
stopifnot(is.null(next_support$quality), !next_support$calibrated)
```

Every delivered position has spatial support. Numeric support varies by
band. Nonfinite samples are always excluded. For a finite sample use the
following acquisition rules.

| Context | Numeric support | Interpretation |
|----|----|----|
| `missing`, `incomplete` | TRUE | The detector result is absent or inconclusive. |
| `ambient_clear` | TRUE | The flag is false and the reported count is zero. |
| `ambient_warning` | TRUE | A positive flag or count needs separate review. |
| `conflict`, `malformed` | NA | Resolve the log before using finite samples. |

Keep only explicit TRUE values for a numeric calculation and report the
unknown denominator separately. A study may also exclude entire
acquisitions according to a predefined policy. A detector count provides
no coordinates for a pixel mask. The mode in a log provides no
radiometric scale. Verify calibration, wavelengths and quality
independently for quantitative work.

## Example 1. Compare a bright region with its surroundings

``` r

cube <- tivis_read_cube(f)
dim(cube)
#> [1] 12 16  8
range(attr(cube, "wavelengths"))
#> [1] 500 535
```

The convenience reader attaches its nominal wavelength convention as an
attribute. For 100 bands it assumes 500–995 nm in 5 nm steps. The file
header stores no wavelengths. Use a declared profile for spectral work.

``` r

head(tivis_get_wavelengths(100L))
#> [1] 500 505 510 515 520 525
```

The array is ordinary R data, so base graphics are enough for a first
look. This plot places storage row 1 at the top. Confirm the display
orientation for each acquisition before interpreting coordinates. The
bundled example is a synthetic 16 × 12 pixel cube with eight bands: a
disc of higher reflectance on a diagonal gradient. The colour key gives
the scale.

``` r

wl <- attr(cube, "wavelengths")
band <- cube[, , 4]
disc <- band > mean(range(band))
pal <- hcl.colors(64, "viridis")

op <- par(no.readonly = TRUE)
layout(matrix(1:3, nrow = 1), widths = c(3.8, 0.95, 3.25))

# band image: x is the column, y the row, with row 1 at the top
par(mar = c(4.2, 4.2, 2.6, 0.6), cex = 0.85)
image(
  x = seq_len(ncol(band)), y = seq_len(nrow(band)), z = t(band),
  ylim = c(nrow(band) + 0.5, 0.5), col = pal, useRaster = TRUE,
  yaxt = "n", xlab = "Column (x)", ylab = "Row (y)",
  main = sprintf("Reflectance, band 4 (%d nm)", wl[4])
)
axis(2, at = c(1, 4, 8, 12), las = 1)

# colour key for the band image
par(mar = c(4.2, 0.4, 2.6, 3.4), cex = 0.85)
key <- seq(min(band), max(band), length.out = length(pal))
image(
  x = 1, y = key, z = t(key), col = pal, useRaster = TRUE,
  axes = FALSE, xlab = "", ylab = ""
)
axis(4, las = 1)
box()

# mean spectra of the disc and of everything else
par(mar = c(4.2, 4.2, 2.6, 0.8), cex = 0.85)
spectrum <- function(mask) apply(cube, 3, function(b) mean(b[mask]))
plot(
  wl, spectrum(disc), type = "b", pch = 16, col = "#0072B2",
  ylim = c(0, 0.5), las = 1,
  xlab = "Wavelength (nm)", ylab = "Mean reflectance", main = "Mean spectra"
)
lines(wl, spectrum(!disc), type = "b", pch = 17, lty = 2, col = "#D55E00")
legend(
  "bottomright", legend = c("Disc", "Background"), pch = c(16, 17),
  lty = c(1, 2), col = c("#0072B2", "#D55E00"), bty = "n"
)
par(op)
```

![Two panels. Left: false-colour image of band 4 (515 nm) of the bundled
16 by 12 pixel example cube, with a colour key for reflectance from
about 0.15 to 0.48. A disc of high reflectance, about 0.4 to 0.48, sits
in the centre of a gradient that rises from about 0.15 in the upper left
to about 0.35 in the lower right. The y axis is labelled Row and runs
downwards from 1 to 12. Right: mean reflectance of the disc and of the
background across the eight bands from 500 to 535 nm. Both curves peak
at 515 nm, the disc at about 0.39 and the background at about
0.24.](tivis_files/figure-html/first-look-1.png)

The threshold defines a bright region in band 4. The resulting
difference at that same band is partly a consequence of this selection.
For an independent comparison, define regions before examining the
intensity.

Selecting fewer bands limits the memory needed for the result. These
three positions form a spectral subset. Their short wavelength range
cannot provide a natural-colour RGB image.

``` r

rgb_bands <- tivis_read_cube(f, bands = c(1L, 3L, 5L))
dim(rgb_bands)
#> [1] 12 16  3
attr(rgb_bands, "wavelengths")
#> [1] 500 510 520
```

Where the wavelength axis must not be assumed, for instance with another
camera model,
[`tivis_read_cube_profiled()`](https://cttir.github.io/tivis.r/reference/tivis_read_cube_profiled.md)
reads the same samples and records the source of the axis. The axis
remains `NA` unless explicitly specified.

``` r

undeclared <- tivis_read_cube_profiled(f)
attr(undeclared, "wavelength_evidence")
#> [1] "unavailable"
attr(undeclared, "wavelengths")
#> [1] NA NA NA NA NA NA NA NA

declared <- tivis_read_cube_profiled(f, wavelengths = seq(500, 535, by = 5))
attr(declared, "wavelength_evidence")
#> [1] "caller_declared"
```

## Example 2. Recover the same region from tiles and display coordinates

Imagine that an independent orientation target established a bottom-up
storage order. This is a declared convention for the synthetic exercise.
The marked corner moves between storage and display. Its spectral values
must remain identical.

``` r

layout_profile <- tivis_profile(f, list(row_order = "bottom_up"))
display <- tivis_read_window(f, bands = 4L, profile = layout_profile,
                             space = "display")
corner <- tivis_read_window(f, 2:4, 12:15, 4L, layout_profile, "display")
stored <- tivis_read_window(f, 11:9, 12:15, 4L)
stopifnot(identical(corner$data, stored$data),
          identical(corner$source_rows, 11:9))
data.frame(display = corner$rows, storage = corner$source_rows)
#>   display storage
#> 1       2      11
#> 2       3      10
#> 3       4       9
```

``` r

op <- par(mfrow = c(1, 2), mar = c(4, 3.6, 2.4, 0.6), cex = 0.85)
draw_grid <- function(z, y, title) {
  image(1:16, 1:12, t(z), ylim = c(12.5, 0.5), asp = 1,
        col = pal, zlim = range(band), xlab = "Column",
        ylab = "Row", main = title, las = 1)
  rect(11.5, y - 0.5, 15.5, y + 2.5, border = "#173451", lwd = 4)
  rect(11.5, y - 0.5, 15.5, y + 2.5, border = "white", lwd = 2)
}
draw_grid(band, 9, "Storage rows 9 to 11")
draw_grid(display$data[, , 1], 2, "Display rows 2 to 4")
```

![The same twelve samples are outlined near the lower right in storage
and the upper right in display space. Their column positions do not
change.](tivis_files/figure-html/display-pair-1.png)

``` r

par(op)
```

Calculate the mean tile by tile to avoid retaining the entire cube in
memory. Edge tiles contain fewer pixels. Returning a sum and count for
each tile gives every supported pixel equal weight. The function checks
acquisition context between callbacks. A changed log interrupts the
walk.

``` r

parts <- tivis_map_windows(f, function(w) {
  valid <- tivis_numeric_support(w)$valid
  keep <- !is.na(valid) & valid
  c(total = sum(w$data[keep]), n = sum(keep),
    unknown = sum(is.na(valid)), bytes = w$bytes_read)
}, tile = c(5, 7), bands = 4L, profile = layout_profile, space = "display")
tiles <- do.call(rbind, parts)
totals <- colSums(tiles)
weighted <- sum(tiles[, "total"]) / sum(tiles[, "n"])
stopifnot(nrow(tiles) == 9, totals["n"] == length(band),
          totals["unknown"] == 0, isTRUE(all.equal(weighted, mean(band))))
totals
#>      total          n    unknown      bytes 
#>   58.75493  192.00000    0.00000 6144.00000
c(weighted = weighted, equal_tile_weight = mean(tiles[, "total"] / tiles[, "n"]))
#>          weighted equal_tile_weight 
#>         0.3060153         0.3008328
```

There are 192 selected values. The reader still reads all eight bands of
each pixel because its spectrum occupies contiguous bytes. The
6,144-byte payload count excludes the header and metadata. Tiling limits
the working array and makes the denominator visible.

### Check every band before summarising a region

A missing strip in one band can change which pixels contribute to a
spectrum. Register the mask in window coordinates first. In this
example, the first two rows lie outside the region and one membership
decision is missing.

``` r

piece <- tivis_read_window(tivis_example_file(), 1:10, 1:12, c(3, 1, 2))
region <- matrix(TRUE, 10, 12)
region[1:2, ] <- FALSE
region[3, 1] <- NA
coverage <- tivis_band_coverage(piece, region)
coverage$bands
#>   band pixels valid unknown nonfinite selected selected_valid selected_unknown
#> 1    3    120   120       0         0       95             95                0
#> 2    1    120   120       0         0       95             95                0
#> 3    2    120   120       0         0       95             95                0
#>   selected_nonfinite
#> 1                  0
#> 2                  0
#> 3                  0
coverage$unknown_membership
#> [1] 1
table(coverage$selected_complete, useNA = "always")
#> 
#> TRUE <NA> 
#>   95   25
```

Compare `nonfinite` across the window with `selected_nonfinite` inside
the region. Use the same complete pixels across bands for a common
denominator. A region with no selected pixels cannot support a mean. The
count of complete spectra addresses numerical availability only. Review
acquisition conditions and calibration separately.

## Acquisition metadata

The Suite writes an INI-style log with German section names, `latin1`
encoding and comma decimal separators. All three are handled, and values
are coerced to numerics and logicals where that is unambiguous.

``` r

log_file <- system.file("extdata", "example_meta.log", package = "tivis.r")
meta <- tivis_get_metadata(log_file)
str(meta, max.level = 2)
#> List of 4
#>  $ Camera             :List of 5
#>   ..$ CamID         : chr "0000-00000"
#>   ..$ Exposure      : num 90
#>   ..$ analoger Gain : num 8
#>   ..$ digitaler Gain: num 32
#>   ..$ Speed         : num 950
#>  $ SW                 :List of 2
#>   ..$ Name   : chr "TIVITA® Suite"
#>   ..$ Version: chr "1.6.0.1"
#>  $ Fremdlichterkennung:List of 3
#>   ..$ Fremdlicht erkannt?: logi FALSE
#>   ..$ PixelmitFremdlicht : num 0
#>   ..$ Intensity Grenzwert: num 7
#>  $ Aufnahme           :List of 1
#>   ..$ Aufnahmemodus: chr "Reflektanz"
```

Note that `Intensity Grenzwert`, written as `7,000000`, comes back as
the number `7` rather than a string, while text that merely contains a
comma is left alone. A value the Suite wrote in double quotes is a
string and stays one: the version below is not turned into a number, and
an identifier keeps its leading zeros.

``` r

meta$Fremdlichterkennung$`Intensity Grenzwert`
#> [1] 7
meta$SW$Version
#> [1] "1.6.0.1"
meta$Camera$CamID
#> [1] "0000-00000"
```

## External reference material

An independent record of band centres can resolve an uncertain axis
without changing the original samples. This exercise creates a synthetic
certificate for the eight-band fixture. In a real study, check the
issuer, signal type, instrument, setup, exposure units, temporal
coverage and uncertainty budget. Keep the approved digest separately.
Calculating a digest from a file of unknown origin cannot establish
authenticity.

``` r

# Demonstration with a synthetic axis. A real pin must come from review.
f <- tivis_example_file()
sha <- function(path) digest::digest(file = path, algo = "sha256")
protocol <- tempfile()
certificate <- tempfile()
writeLines("Synthetic axis example", protocol)
tab <- data.frame(
  role = "sample", source_sha256 = sha(f),
  log_sha256 = sha(sub("SpecCube.dat$", "meta.log", f)),
  sensor_id = "0000-00000", grid_id = "example", response_id = "fixture",
  setup_id = "test", integration_time_ms = "none", analog_gain = "none",
  digital_gain = "none", temperature_c = "none", protocol_sha256 = sha(protocol),
  method = "axis", signal = "native", scale = "none", scale_uncertainty = "none",
  qa_sha256 = "none", wavelengths_nm = paste(seq(502, 537, 5), collapse = "|"),
  uncertainty_nm = paste(rep(0.5, 8), collapse = "|"))
utils::write.csv(tab, certificate, row.names = FALSE)
files <- c(protocol = protocol)
ref <- tivis_reference(f, certificate, sha(certificate), files)
w <- tivis_read_reference(f, ref, certificate, files, 1:2, 1:3, c(2, 1))
w$wavelengths
#> [1] 507 502
```

The two selected bands have centres of 507 and 502 nm in that order.
Their standard uncertainties are stored in native order. Select them
with `w$reference$uncertainty_nm[w$bands]`. The example has no quality
mask and no multiplier. An absent mask remains unknown.

Use the source digest to request the correct calibration records. The
wavelength axis in this example is determined from the reviewed
certificate. The other requirements remain visible even after
verification.

``` r

before <- tivis_calibration_audit(f)
after <- tivis_calibration_audit(f, ref, certificate, files)
stopifnot(!before$axis_bound, after$axis_bound, !after$calibrated,
          is.na(after$qa_overlap), !after$scale_ready, !after$pair_ready)
after$roles[c("role", "context", "mode", "qa_pixels")]
#>     role       context        mode qa_pixels
#> 1 sample ambient_clear reflectance        NA
after$missing
#> [1] "scale_or_matched_pair" "sample.qa"
```

A bare `SpecCube.dat` can carry independently bound axis evidence with
`log_sha256 = "none"`. Its ambient status remains unresolved. An
explicit Absorbance entry prevents relabelling the export as linear or
reflectance. For a raw pair, inspect each role. Even three populated
masks may have no pixel in common. A positive overlap is necessary and
says nothing about the denominator or saturation in the selected window.

For a reviewed reflectance multiplier, the `scale` method requires the
corresponding positive standard uncertainty, clear acquisition context
and independent pixel QA. For an uncorrected linear instrument, `pair`
pins the sample, white and dark cubes and checks their conditions.
Review all three masks before any calculation. A pair without all three
masks, explicit linear modes and clear ambient evidence remains
available for inspection only. See
[`?tivis_reference`](https://cttir.github.io/tivis.r/reference/tivis_reference.md)
for the complete format. Do not apply a second white correction to a
Suite reflectance export.

## Example 3. Attach external quality evidence to a window

For the synthetic example, suppose a reviewer excluded a central region
independently of its observed intensity. Use one byte per storage pixel
and pin that file alongside the axis certificate. This example leaves
the scale unknown. It shows what an external mask changes and why the
original numeric support should stay available.

``` r

qa_file <- tempfile()
qa <- matrix(TRUE, 12, 16)
qa[4:9, 6:11] <- FALSE
writeBin(as.raw(qa), qa_file)
tab$qa_sha256 <- sha(qa_file)
utils::write.csv(tab, certificate, row.names = FALSE)
files <- c(files, qa = qa_file)
review <- tivis_reference(f, certificate, sha(certificate), files,
                          profile = layout_profile)
checked <- tivis_read_reference(f, review, certificate, files, space = "display")
support <- tivis_numeric_support(checked)
stopifnot(identical(checked$qa, qa[12:1, ]),
          is.null(support$quality), !support$calibrated,
          all(support$valid), sum(checked$qa) == 156)
data.frame(delivered = length(checked$qa), retained = sum(checked$qa),
           excluded = sum(!checked$qa))
#>   delivered retained excluded
#> 1       192      156       36
```

``` r

axis_nm <- checked$wavelengths
all_mean <- apply(checked$data, 3, mean)
review_mean <- apply(checked$data, 3, function(x) mean(x[checked$qa]))
op <- par(mar = c(4, 4.5, 1.5, 0.7))
plot(axis_nm, all_mean, type = "b", pch = 16, col = "#1565c0", lwd = 2,
     ylim = range(all_mean, review_mean) + c(-0.02, 0.05), las = 1,
     xlab = "Synthetic certificate wavelength (nm)", ylab = "Mean stored value")
lines(axis_nm, review_mean, type = "b", pch = 17, col = "#00796b", lwd = 2, lty = 2)
legend("top", horiz = TRUE, bty = "n", pch = c(16, 17), lty = c(1, 2),
       col = c("#1565c0", "#00796b"), legend = c("All 192", "Retained 156"))
```

![The mean spectrum over all 192 positions exceeds the mean over the 156
retained positions. The two curves follow the same eight-band
pattern.](tivis_files/figure-html/external-change-1.png)

``` r

par(op)
```

The two means describe different regions. The difference between the two
estimates indicates the sensitivity of the summary to the specified
exclusion. It does not show that the exported pixels are defective. A
changed mask should invalidate the binding even if the image and log
still match.

``` r

writeBin(as.raw(!qa), qa_file)
denied <- tryCatch({
  tivis_verify_reference(f, review, certificate, files)
  FALSE
}, error = function(e) grepl("digest mismatch", conditionMessage(e)))
stopifnot(denied)
unlink(c(protocol, certificate, qa_file))
```

## Whole recordings and archives

[`tivis_measurement()`](https://cttir.github.io/tivis.r/reference/tivis_measurement.md)
bundles the cube with the available companion files.

``` r

m <- tivis_measurement(f)
names(m)
#> [1] "cube"        "wavelengths" "metadata"    "references"  "timestamp"  
#> [6] "path"
dim(m$cube)
#> [1] 12 16  8
```

Each artefact of a recording is named `YYYY_MM_DD_HH_MM_SS_<what>`. The
acquisition time is extracted from this name by
[`tivis_parse_timestamp()`](https://cttir.github.io/tivis.r/reference/tivis_parse_timestamp.md).
As the name contains the local clock time of the acquisition computer
without a time zone, the digits are labelled UTC unless the time zone of
the recording site is supplied.

``` r

tivis_parse_timestamp("2000_01_01_12_00_00_SpecCube.dat")
#> [1] "2000-01-01 12:00:00 UTC"
tivis_parse_timestamp("2000_01_01_12_00_00_SpecCube.dat", tz = "Europe/Berlin")
#> [1] "2000-01-01 12:00:00 CET"
```

For a real archive,
[`tivis_list_measurements()`](https://cttir.github.io/tivis.r/reference/tivis_list_measurements.md)
walks the tree and returns one row per recording, reading only headers.
For content hashes, occurrence identity and exact log associations, use
[`tivis_manifest()`](https://cttir.github.io/tivis.r/reference/tivis_manifest.md).
Rebuild a manifest after moving a file or changing an archive member.

``` r

ms <- tivis_list_measurements("/archive/tivita")
nrow(ms)
unique(paste(ms$width, ms$height, ms$bands))
inventory <- tivis_manifest("/archive/tivita", archives = TRUE)
tivis_with_record(inventory[1L, ], function(path) {
  tivis_numeric_support(tivis_read_window(path, 1:4, 1:4, 1L))$context
})
```

## A note on the format

The layout was determined empirically from the periodicity of the sample
stream in real recordings. The autocorrelation of the raw stream peaks
at lag 100 (r = 0.95), the band count, with harmonics at 200, 300 and
400: all bands of a pixel are stored together. The autocorrelation of
one extracted band plane peaks at lag 480 (r = 0.99), the image height,
against r = 0.43 at lag 640, the width: pixels run down columns, not
across rows.

An earlier version of this vignette said the layout and the wavelength
axis had been validated against the Suite’s own `_RGB-Image.png` export.
That comparison was withdrawn. The exported image may carry labels or
margins. Establish registration independently. The nominal wavelength
axis is an assumption of the convenience reader.

An incorrect specification of the dimensions or sample type can go
undetected. As [`array()`](https://rdrr.io/r/base/array.html) recycles
values silently, the reader still returns a cube of the expected size
although its contents are noise. For this reason,
[`tivis_read_header()`](https://cttir.github.io/tivis.r/reference/tivis_read_header.md)
checks the file size against the header and does not guess the format.

## Where this fits

`tivis.r` is a format reader, deliberately narrow. Cube construction,
preprocessing and tissue indices live in
[`hyperspectR`](https://github.com/CTTIR/hyperspectR); publication-grade
rendering lives in
[`hyperspectaculR`](https://github.com/CTTIR/hyperspectaculR).
