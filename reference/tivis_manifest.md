# Inspect recording occurrences and associated TIVITA files

Source identity is a SHA-256 digest of the cube. Occurrence identity
also covers location. Exact-stem associations do not prove registration.
The manifest is private. Paths, timestamps and original log bytes must
be redacted before sharing. A timestamp has no assumed time zone.

## Usage

``` r
tivis_manifest(root, archives = FALSE, profile = NULL, max_bytes = 1024^3)

tivis_with_record(record, FUN, ..., max_bytes = 1024^3)
```

## Arguments

- root:

  Directory to inspect recursively.

- archives:

  Inspect ZIP files one member at a time in private temporary storage.
  Only cubes and exact matching logs are staged.

- profile:

  Optional profile to verify against each recording.

- max_bytes:

  Maximum uncompressed bytes per staged cube.

- record:

  A single row from the manifest.

- FUN:

  A function accepting a checked local file path. Archive paths exist
  only during the call.

- ...:

  Additional arguments passed to FUN.

## Value

A data frame of occurrences with list columns for private metadata and
named assets. The unmatched_logs attribute contains orphan log names.
The context and log_sha256 columns record
[`tivis_numeric_support()`](https://cttir.github.io/tivis.r/reference/tivis_numeric_support.md)
evidence. The callback also verifies the log digest when this column is
present. Rebuild older manifests to enable this check. The callback form
returns the result of FUN. If present, the occurrence digest must match
the path, member and source before the callback. Rebuild the manifest
after moving a file.
