# tivis.r: Read Diaspective Vision TIVITA Hyperspectral Recordings

Reads hyperspectral imaging data written by the Diaspective Vision
'TIVITA Suite', used for intraoperative tissue and perfusion imaging.
Parses the binary 'SpecCube.dat' container (big-endian float32 samples
in band-interleaved-by-pixel order behind a 12-byte dimension header),
the German-language acquisition metadata log, and the parameter images
the Suite exports alongside each recording (oxygenation, NIR perfusion,
tissue haemoglobin and water indices). The reader requires no vendor
software development kit and contains no compiled code. It is a
companion to 'cuvis.r', which covers Cubert snapshot cameras, and a data
source for 'hyperspectR'.

## See also

Useful links:

- <https://github.com/cttir/tivis.r>

- <https://cttir.github.io/tivis.r/>

- Report bugs at <https://github.com/cttir/tivis.r/issues>

## Author

**Maintainer**: R. Heller <raban.heller@uni-ulm.de>
([ORCID](https://orcid.org/0000-0001-8006-9742)) (affiliation: Ulm
University) \[copyright holder\]

Authors:

- R. Heller <raban.heller@uni-ulm.de>
  ([ORCID](https://orcid.org/0000-0001-8006-9742)) (affiliation: Ulm
  University) \[copyright holder\]
