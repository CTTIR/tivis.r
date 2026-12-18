# Locate gaps in native spectra and count affected region samples

A band can have missing samples outside a region while every selected
spectrum is intact. Check this before calculating a regional spectrum.
The function preserves the chosen band order. Repeated coordinates would
weight some samples more than once and are rejected.

## Usage

``` r
tivis_band_coverage(window, mask = NULL, expected_qc = NULL)
```

## Arguments

- window:

  Unmodified window from
  [`tivis_read_window()`](https://cttir.github.io/tivis.r/reference/tivis_profile.md).

- mask:

  Logical matrix on exactly the rows and columns of this window in the
  same order. Supply a registered mask. A matching shape alone cannot
  verify registration. Only TRUE selects a pixel. NA denotes unknown
  membership. NULL selects the entire window.

- expected_qc:

  Optional acquisition record for
  [`tivis_numeric_support()`](https://cttir.github.io/tivis.r/reference/tivis_numeric_support.md).

## Value

A list with a `bands` data frame giving counts for the window and its
selected subset. For each band the valid, unknown and nonfinite counts
sum to the corresponding number of pixels. `complete` is TRUE where all
requested bands have native support, FALSE where any sample is
nonfinite, and NA otherwise. `selected_complete` is NA outside the
selected region. `membership` and `unknown_membership` retain missing
decisions. The selection digest and context refer to the supplied
window. No calibration, device quality or correction is inferred.

## Examples

``` r
w <- tivis_read_window(tivis_example_file(), 1:4, 1:6, c(3, 1))
m <- matrix(TRUE, 4, 6)
m[1, ] <- FALSE
tivis_band_coverage(w, m)$bands
#>   band pixels valid unknown nonfinite selected selected_valid selected_unknown
#> 1    3     24    24       0         0       18             18                0
#> 2    1     24    24       0         0       18             18                0
#>   selected_nonfinite
#> 1                  0
#> 2                  0
```
