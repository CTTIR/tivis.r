# Audit the calibration evidence for one SpecCube

Hash an immutable source and review its acquisition context. A bare
`SpecCube.dat` never inherits a neighbouring log. Explicit Absorbance
identifies an exported signal only. Its base and conversion history are
unknown. RawLinear alone cannot establish linearity. Ambient counts
describe the acquisition as a whole and cannot localise affected pixels.

## Usage

``` r
tivis_calibration_audit(
  path,
  reference = NULL,
  certificate = NULL,
  materials = NULL
)
```

## Arguments

- path:

  Sample file ending in `_SpecCube.dat` or named `SpecCube.dat`.

- reference:

  Optional
  [`tivis_reference()`](https://cttir.github.io/tivis.r/reference/tivis_reference.md)
  binding. If supplied, all evidence is checked anew against its pins.

- certificate, materials:

  The certificate path and named file paths used to bind the reference.
  Omit both when inspecting an unbound file.

## Value

A private list with source SHA-256, header, evidence method, reference
ID, per-role log context and QA counts, number of common QA pixels (`NA`
when any mask is absent), binding checks and missing prerequisites.
`scale_ready` or `pair_ready` requires nonempty QA support and evidence
for the corresponding route. The list records `calibrated = FALSE` even
when ready. This screen does not evaluate sample values, denominator
support, saturation, registration, response curves, uncertainty or
clinical validity. Retain the report digest independently to detect
changes. A digest cannot authenticate the issuer.

## Examples

``` r
a <- tivis_calibration_audit(tivis_example_file())
a$roles[c("role", "context", "mode", "qa_pixels")]
#>     role       context        mode qa_pixels
#> 1 sample ambient_clear reflectance        NA
a$missing
#> [1] "certificate_protocol"  "axis_with_uncertainty" "scale_or_matched_pair"
#> [4] "sample.qa"            
```
