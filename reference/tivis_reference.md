# Bind a SpecCube to reviewed external evidence

Pins one acquisition to a reviewed axis, reflectance multiplier or pair
of raw white and dark references. Obtain the expected SHA-256 through an
independent trusted channel. Review the protocol and its source material
before pinning. Content identity alone cannot authenticate the issuer,
establish traceability or verify a calibration experiment.

## Usage

``` r
tivis_reference(
  path,
  certificate,
  certificate_sha256,
  materials = NULL,
  profile = NULL
)

tivis_verify_reference(path, reference, certificate, materials = NULL)

tivis_read_reference(
  path,
  reference,
  certificate,
  materials = NULL,
  rows = NULL,
  cols = NULL,
  bands = NULL,
  space = c("storage", "display")
)
```

## Arguments

- path:

  Sample file ending in `_SpecCube.dat` or named `SpecCube.dat`. Bare
  names require `log_sha256 = "none"` and support axis or pair
  inspection only. Retain the matching log for named files.

- certificate:

  Path to a restricted ASCII CSV of at most 1 MiB.

- certificate_sha256:

  Independently retained lowercase SHA-256 hex.

- materials:

  Named character vector of file paths. Supply `protocol` and, for the
  pair method, `white` and `dark` SpecCube files. Supply `qa`,
  `white_qa` and `dark_qa` only for declared masks, as applicable.

- profile:

  Optional
  [`tivis_profile()`](https://cttir.github.io/tivis.r/reference/tivis_profile.md)
  with compatible geometry and declarations. Display reads require a
  declared row direction.

- reference:

  An unchanged result of `tivis_reference()`.

- rows, cols, bands, space:

  Selections as in
  [`tivis_read_window()`](https://cttir.github.io/tivis.r/reference/tivis_profile.md).

## Value

A private reference binding with exact digests, per-role acquisition
details, profile, axis uncertainty, scale and scale uncertainty.
Verification reconstructs it from disk. Reading verifies before and
after the read and returns a native window with `reference` and `qa`.
Paired reads include unscaled `white` and `dark` arrays and their
`white_qa` and `dark_qa`. Masks are logical matrices or NULL. The reader
never applies a calibration or fills device quality words. Bound
profiles require this verified read path. Ordinary window reads and
manifests refuse to reuse a bound profile without its evidence.

## Details

Use one header with these column names in order and one row per role.
Tokens may be quoted. Use decimal points, no whitespace or empty fields
and the literal `none` only where allowed below.

1.  `role`, `source_sha256`, `log_sha256`. Use `sample` first. The pair
    method adds `white` then `dark`. All cubes must have distinct hashes
    and matching dimensions. Pin the exact log bytes or use `none` for
    absence. A malformed or conflicting log prevents binding.

2.  `sensor_id`, `grid_id`, `response_id`, `setup_id`. Use stable
    identifiers starting with an alphanumeric character. Additional
    characters may include dot, colon, underscore and hyphen. Match
    CamID when present.

3.  `integration_time_ms`, `analog_gain`, `digital_gain`,
    `temperature_c`. Use positive time and gain settings and temperature
    in degrees Celsius. Only axis-only evidence allows `none` for
    unknown conditions. Supply exposure only if the external protocol
    documents the log number in milliseconds. The log itself does not
    establish that unit.

4.  `protocol_sha256`, `method`, `signal`. Pin an external document
    recording review, instrument, setup, response, timing, uncertainty,
    validity interval and QA procedure. Use `axis` with `native`,
    `scale` with `reflectance`, or `pair` with `raw_linear`. The latter
    explicitly attests linear uncorrected signals. A recorded mode must
    then equal `RawLinear` (an explicit protocol token). Never
    reinterpret or relabel a reflectance export as raw camera counts.

5.  `scale`, `scale_uncertainty`. For `scale` provide a positive
    multiplier to reflectance fraction and positive absolute standard
    uncertainty of that multiplier. The log must show reflectance and
    clear ambient evidence. Use `none` in both columns for other
    methods.

6.  `qa_sha256`. Pin one byte per storage pixel in column-major order
    (row fastest), 1 usable and 0 excluded. Maximum size is 64 MiB. Use
    `none` for absence. Scaling requires QA. Pair reads without three
    masks, three explicit linear modes and three clear contexts are
    inspection only.

7.  `wavelengths_nm`, `uncertainty_nm`. Each field is a pipe-separated
    vector in native band order. Supply strictly increasing positive
    band centres and positive standard uncertainties, both in nm.

All fields except role and the three file-specific digests (cube, log
and QA) must agree exactly across roles. The `pair_ready` flag requires
at least one common QA pixel. Use
[`tivis_calibration_audit()`](https://cttir.github.io/tivis.r/reference/tivis_calibration_audit.md)
to locate missing evidence. Check sensor linearity, saturation,
denominator support, target reflectance, alignment and uncertainty
downstream before calculating calibrated results. Use immutable files
during reads. Hashing large references twice trades speed for detection
of changes. Keep sensor identifiers and certificates private.

## Examples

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
unlink(c(protocol, certificate))
```
