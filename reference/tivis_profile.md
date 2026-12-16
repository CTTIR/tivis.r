# Explicit SpecCube layout and bounded reads

Only native big-endian SpecCube files are accepted. The affine matrix
maps zero-based storage pixel centres to zero-based display pixel
centres. With unknown row direction only storage reads are permitted.
Arrays use row, column, band order. Flags are additive bits (1
nonfinite, 2 negative, 4 above one, 8 zero) in stored units. These are
descriptive, not exclusions. No implicit scaling, masking, registration,
wavelength or time inference.

## Usage

``` r
tivis_profile(header, declaration = list(), evidence = list())

tivis_read_window(
  path,
  rows = NULL,
  cols = NULL,
  bands = NULL,
  profile = NULL,
  space = c("storage", "display")
)

tivis_map_windows(
  path,
  FUN,
  tile = c(64L, 64L),
  bands = NULL,
  profile = NULL,
  space = c("storage", "display"),
  ...
)
```

## Arguments

- header:

  A file path or a validated
  [`tivis_read_header()`](https://cttir.github.io/tivis.r/reference/tivis_read_header.md)
  result.

- declaration:

  Named list with optional width, height, bands, row_order (bottom_up or
  top_down), wavelengths (nm), value_unit, scale (positive multiplier),
  device, version and response_id.

- evidence:

  Named list of provenance labels for declared properties.

- path:

  SpecCube file.

- rows, cols, bands:

  One-based selectors. NULL selects the entire axis.

- profile:

  A profile from this function or NULL for undeclared storage.

- space:

  Requested coordinate convention.

- FUN:

  Callback receiving one window. Return small summaries to keep the
  iteration bounded.

- tile:

  Maximum rows and columns per tile.

- ...:

  Additional arguments to FUN.

## Value

A layout profile, a list of data, flags, source coordinates, QC and byte
count (payload reads only), or a list of callback results. Window QC
carries the acquisition context and log digest. The context_id binds the
QC snapshot and profile for
[`tivis_numeric_support()`](https://cttir.github.io/tivis.r/reference/tivis_numeric_support.md).
selection_id checks the coordinate convention, requested and source
positions, and selected wavelengths. Neither digest covers the samples.
Use immutable sources during a tiled walk. A change to the acquisition
context between tiles aborts the walk before another callback.

## Examples

``` r
path <- tivis_example_file()
profile <- tivis_profile(path, list(row_order = "bottom_up"))
tivis_read_window(path, 1, 1, 1, profile, "display")$data
#> , , 1
#> 
#>           [,1]
#> [1,] 0.1757744
#> 
```
