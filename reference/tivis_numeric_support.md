# Numeric support for a native SpecCube window

Reports the support of stored samples independently of radiometric
calibration, physiological validity and device quality. A successful
read delivers every selected pixel. The SpecCube payload contains no
separate per-pixel quality plane. Keep its absence explicit.

## Usage

``` r
tivis_numeric_support(window, expected_qc = NULL)
```

## Arguments

- window:

  An unmodified result of
  [`tivis_read_window()`](https://cttir.github.io/tivis.r/reference/tivis_profile.md).

- expected_qc:

  Optional complete `qc` list retained from a previous read of the same
  acquisition. Changes, including different log bytes with unchanged
  parsed fields, abort the comparison.

## Value

A list with `valid` in row, column, band order and `spatial` in row,
column order. The latter records delivered positions only. `quality` is
NULL, `basis` is `"finite_native"`, and `calibrated` is FALSE. The
result also includes `context`, `qc`, `profile_id` and `log_sha256` (NA
without a log).

## Details

Nonfinite samples are always FALSE. Finite samples, including negative,
zero and above-one values, are TRUE unless the log is `malformed` or in
`conflict`, in which case they are NA. Preserve the window's native
values and descriptive flags. No clipping or physical conversion occurs.

A positive ambient count or detector flag gives `ambient_warning`.
`ambient_clear` requires a negative flag and an explicit zero count.
Absent logs are `missing`. Records without decisive ambient evidence are
`incomplete`. These states describe the acquisition, never individual
affected pixels. No quality, exposure unit or calibration is inferred.
The optional comparison checks the supplied snapshots. Read a fresh
window to detect subsequent changes on disk. A selection digest guards
against accidental changes to coordinates and wavelengths. Re-read
windows created before this field was added.

## Examples

``` r
f <- tivis_example_file()
first <- tivis_read_window(f, 1:2, 1:3, 1:2)
support <- tivis_numeric_support(first)
table(support$valid, useNA = "always")
#> 
#> TRUE <NA> 
#>   12    0 
second <- tivis_read_window(f, 3:4, 1:3, 1:2)
tivis_numeric_support(second, expected_qc = first$qc)$context
#> [1] "ambient_clear"
```
