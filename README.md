# tivis.r <picture class="cttir-readme-logo"><source class="cttir-logo-dark-source" media="(prefers-color-scheme: dark)" srcset="man/figures/logo-with-name-dark.png" /><img src="man/figures/logo-with-name.png" align="right" alt="tivis.r logo" width="120" height="139" /></picture>


<!-- badges: start -->
[![R-CMD-check](https://github.com/CTTIR/tivis.r/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/CTTIR/tivis.r/actions/workflows/R-CMD-check.yaml)
[![pkgdown](https://github.com/CTTIR/tivis.r/actions/workflows/pkgdown.yaml/badge.svg)](https://cttir.github.io/tivis.r/)
[![Lifecycle: experimental](https://img.shields.io/badge/lifecycle-experimental-orange.svg)](https://lifecycle.r-lib.org/articles/stages.html#experimental)
<!-- badges: end -->

Zenodo DOI reserved for the release: `10.5281/zenodo.21889970` (not yet published).

[CTTIR](https://cttir.github.io/website/) · [Hyperspectral imaging](https://cttir.github.io/website/projects/hsi-tissue-characterization/) · [hyperloom](https://github.com/CTTIR/hyperloom)

Read hyperspectral recordings written by the **Diaspective Vision TIVITA
Suite**, used for intraoperative tissue and perfusion imaging.

`tivis.r` is the TIVITA counterpart to
[`cuvis.r`](https://github.com/CTTIR/cuvis.r), which covers Cubert snapshot
cameras. The important practical difference: the TIVITA container is a plain
binary format, so **this package needs no vendor SDK and contains no compiled
code** — nothing to install beyond R itself.

Both packages feed [`hyperspectR`](https://github.com/CTTIR/hyperspectR), which
owns the `hsi_cube` class and the analysis pipeline.

## Quickstart

Use the bundled example to inspect the header and read two bands from a
small window. Rows and columns start at one in storage order.

```r
library(tivis.r)
file <- tivis_example_file()
tivis_read_header(file)
window <- tivis_read_window(file, rows = 1:2, cols = 1:3, bands = c(1L, 4L))
dim(window$data)
window$wavelengths
support <- tivis_numeric_support(window)
table(support$valid, useNA = "always")
support$context
```

The result has two rows, three columns and two bands. Wavelengths stay
unknown until a source profile supplies them. Numeric support means the
sample was delivered and finite. The reader retains signed, zero and
above-one values. Missing logs stay explicit. A positive ambient count or
detector flag warns about the acquisition without locating affected pixels.
Conflicting or malformed logs make finite samples unresolved. No vendor
quality plane or physical conversion is inferred. Support checks verify
the selection and acquisition context. Read older windows again to include
the selection digest. A tiled walk stops if the log changes between tiles.
Rebuild the manifest when moving a recording or archive member.

## External reference material

Use [the certificate example](https://github.com/CTTIR/tivis.r/blob/main/vignettes/tivis.Rmd#external-reference-material)
when a reviewed protocol supplies band centres, a reflectance multiplier
or separate linear raw measurements. `tivis_reference()` binds the reviewed
files by SHA-256. `tivis_read_reference()` rechecks them and returns native
values together with the external masks and uncertainties. A reflectance
label alone supplies neither an absolute scale nor a raw reference pair.

Run `tivis_calibration_audit(path)` before requesting evidence. Repeat
with the bound reference, certificate and materials to check the source,
each exposure's acquisition context and the overlap of its quality masks.
An Absorbance export carries no documented logarithm base. Request a
documented reflectance export or unprocessed linear acquisitions.

## Guides

| Guide | What you will learn |
|:--|:--|
| [Read a TIVITA scan](https://github.com/CTTIR/tivis.r/blob/main/vignettes/tivis.Rmd) | Compare regions, check display orientation and stream edge tiles. |
| [External evidence](https://github.com/CTTIR/tivis.r/blob/main/vignettes/tivis.Rmd#external-reference-material) | Pin a synthetic wavelength axis and compare means with an external mask. |
| [Recorded replay](https://github.com/CTTIR/hypervideoR/blob/main/vignettes/recorded-replay.Rmd) | Distinguish a registered scan series from a continuous recording. |

## Installation

```r
# install.packages("remotes")
remotes::install_github("CTTIR/tivis.r")
```

## Work with a recording archive

```r
library(tivis.r)

# Inspect a recording's geometry without reading 123 MB of samples
tivis_read_header("2000_01_01_12_00_00_SpecCube.dat")
#> $width  [1] 640
#> $height [1] 480
#> $bands  [1] 100

# Read the cube: (rows, cols, bands), with wavelengths attached
cube <- tivis_read_cube("2000_01_01_12_00_00_SpecCube.dat")
dim(cube)
#> [1] 480 640 100

# Everything the Suite stored for one capture
m <- tivis_measurement("2000_01_01_12_00_00_SpecCube.dat")
m$metadata$Camera$Exposure
names(m$references)
#> "NIR-Perfusion" "Oxygenation" "RGB-Image" "THI" "TWI"

# Scan an archive cheaply (headers only)
tivis_list_measurements("/archive/tivita")

# Read without assuming a wavelength axis: declare it, or leave it NA
tivis_read_cube_profiled("2000_01_01_12_00_00_SpecCube.dat")
```

The package ships a small synthetic recording, so everything can be tried
without clinical data: `tivis_read_cube(tivis_example_file())`. See
`vignette("tivis")` for a walk-through.

## The file format

The reader uses the layout observed in SpecCube recordings.

| | |
|---|---|
| Header | 12 bytes: three big-endian `uint32` — width, height, bands |
| Samples | big-endian `float32` |
| Band order | band-interleaved-by-pixel (all bands of a pixel contiguous) |
| Pixel order | **column-major** — y varies fastest |
| Wavelengths | not stored in the file; the reader attaches the nominal axis, 500–995 nm in 5 nm steps (100 bands) |
| Values | Native samples. A reflectance mode entry alone cannot establish calibration. |

A standard `640, 480, 100` header implies exactly
`12 + 640 × 480 × 100 × 4` bytes. The dimensions alone cannot establish
a wavelength axis or spatial registration.

The two ordering questions were settled by measuring the sample stream
directly rather than guessing. Autocorrelation of the raw stream peaks at
**lag 100 (r = 0.95)** — the band count — with harmonics at 200, 300 and 400,
which is the signature of band interleaving by pixel. Autocorrelation of a
single extracted band plane then peaks at **lag 480 (r = 0.99)**, the image
*height*, against r = 0.43 at lag 640, the width: pixels run down columns, not
across rows. Rendering with that ordering produces a sharp clinical image;
every other combination produces tiling, striping or noise.

### A note on validating this

An earlier version of this README claimed the layout was validated at
`r = 0.86` against the Suite's `_RGB-Image.png`. That was wrong, and worth
recording. The figure came from correlating **downsampled** images, and the
reference is dominated by horizontal structure that survives horizontal
tiling — so an image tiled four times across still scored 0.86.

The [independent DKFZ reader](https://github.com/IMSY-DKFZ/htc/blob/main/htc/tivita/hsi.py)
also decodes a big-endian header and float32 samples. For display it
reverses the second file axis and swaps the spatial axes. In tivis.r,
storage reads retain the original row order. For an export confirmed to
use that display convention, declare `row_order = "bottom_up"` and request
`space = "display"` once. The Suite PNG can have a different size and carry
labels. Validate the crop and registration before using its coordinates.

## Related packages

| Package | Role |
|---|---|
| [`cuvis.r`](https://github.com/CTTIR/cuvis.r) | Cubert `.cu3s` via the CUVIS SDK |
| [`hyperspectR`](https://github.com/CTTIR/hyperspectR) | `hsi_cube` class, preprocessing, tissue indices |
| [`hyperspectaculR`](https://github.com/CTTIR/hyperspectaculR) | Publication-grade visualisation |

## Licence

MIT

## Citation

If you use this software, please cite it as:

> R. Heller (2026). *tivis.r: Reading Diaspective Vision TIVITA hyperspectral recordings* (Version 0.2.0) [Computer software]. https://github.com/CTTIR/tivis.r


## Use of LLM tools

Where applicable, LLM tools were used for narrowly defined, non-authorial tasks:
copyediting, prose refinement, Markdown/LaTeX formatting, boilerplate scaffolding
(such as CI configurations and build scripts), and code refactoring. Tools included
[Chat AI](https://kisski.gwdg.de/leistungen/2-02-llm-service/), the KISSKI
(GWDG) service, and self-hosted **Mistral Small (24B, Apache-2.0)** served through
a local **vLLM architecture** on an Ubuntu Linux workstation with Intel
processors and NVIDIA GPUs. Self-hosted use also includes models that were
further trained (fine-tuned) or weight-edited in-house for specific tasks.
All self-hosted models ran locally, with no data sent to third parties.

All scientific claims, methodological choices, analyses, interpretations and
conclusions remain the authors' own. Where applicable, LLM-generated material
must be reviewed and revised before inclusion, and references must be verified
against their DOI, arXiv ID or ISBN.

Local software setup: vLLM with Python/PyTorch, plus R and RStudio.

## Branding

Editable R sources and regeneration instructions are in
[tools/branding](https://github.com/CTTIR/tivis.r/tree/main/tools/branding).
