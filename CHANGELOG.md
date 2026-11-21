# Changelog

## Status — November 20, 2026

Media Vault is an experimental Python toolkit for planning media archive organization,
recording file metadata, and checking copied files against a manifest.

- **Activity:** experimental, with active maintenance. The last merged change was
  November 10, 2026. There are no releases yet; the package version is 0.1.0.
- **Available today:** offline source checks and synthetic file-verification tests.
  Legacy analysis, catalog, and project-organization tools remain in the source.
- **Not supported yet:** a production migration or recovery workflow. The legacy
  NAS Makefile commands are disabled. Passing an offline check does not establish
  that an archive is backed up or safe to remove.
- **Check it yourself:** run `make verify` on Linux with Python 3.12 or newer,
  the gate's required development tools, and complete Git history. It checks source
  and synthetic fixtures without accessing a real media archive.

Changes below follow Keep a Changelog categories. There are no release tags, so
merged changes are grouped by month. Months with no merged changes are omitted.
Unreleased changes are listed separately and do not describe a released feature.

## Unreleased

### Added

- ARM64 Ubuntu targets to build, install, and uninstall the hash-verified Media Vault CLI bundle.

- A public-readable status and change history, so readers can distinguish the
  available offline checks from unfinished archive workflows.

## 2026-11

### Added

- Hash-pinned binary dependencies for a specific offline gate environment, making
  that environment reproducible. This historical lock is platform-specific and
  does not provide a universal installation method.

### Changed

- Replaced the historical design document in the source tree with a small
  integrity index, keeping its byte count and digest available without including
  the archived document itself.

## 2026-10

### Added

- An offline `make verify` source gate, separating code checks from verification
  of real storage content.
- Synthetic verifier tests for successful checks, incomplete input, read errors,
  and rejected filesystem targets, so failures can be checked without an archive.

### Changed

- Clarified that duplicate detection is informational and that successful
  verification never authorizes deletion of original media.

### Fixed

- Made source-history validation work after merge commits, so normal merged
  development remains checkable.
- Made the verification command return failure for incomplete or unsuccessful
  checks instead of reporting a successful overall result.

### Removed

- Disabled the legacy NAS Makefile workflows, including analysis, migration,
  catalog indexing, project linking, and real-storage verification. This is a
  breaking change for callers of those targets; offline source checks remain
  available.

### Security

- Strengthened manifest coverage and filesystem-boundary validation in the
  verifier, reducing the chance that an invalid check could appear successful.
- Added checks that storage-workflow refusals remain effective and that synthetic
  verification does not change its input files.

## 2025-10

### Added

- Initial archive analysis with file metadata, BLAKE3 hashing, duplicate reports,
  and migration manifests, giving users a plan before copying media.
- Initial copy and verification commands with sidecar metadata for copied files.
- A SQLite sidecar catalog and the `media-catalog` command, allowing file metadata
  to be indexed separately from archive contents.
- Project and shoot scaffolding, device mappings, and project aliases for
  organizing footage while referencing original files.

### Changed

- Adopted validated data models and JSON serialization for media files and
  manifests, making exported plans easier for other tools to consume.

### Fixed

- Corrected package metadata and dependency declarations for installation.
- Improved device matching and source-folder handling so configured mappings
  recognize more specific device folders and optional enclosing directories.
