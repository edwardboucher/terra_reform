# Changelog: guacamole

All notable changes to this module. See `../VERSIONING.md` for the versioning rules.

## [1.0.1] - 2026-11-04

### Changed
- `guac-server1` is now tagged `LaunchOnLogin = "true"`. This updates the tag in
  place and does not recreate the instance.
- Added `required_version = ">= 1.2.0"` to the `terraform` block in `provider.1.tf`.

## [1.0.0] - 2026-10-28

### Baseline
- Vendored from terra_reform `modules/guacamole` @ `a971fc2`.
- Includes the earlier upstream changes: the embedded `provider "aws"` block was
  removed so the caller's `default_tags` apply, and the `volume_tags` variable was
  added for the server's EBS volumes.
