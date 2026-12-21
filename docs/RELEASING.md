# Releasing

This repository is a companion set of configuration templates, scripts, and
documentation for *The Quiet Home Server Handbook*. Releases are GitHub
Releases backed by semantic versioning tags; there is no package registry
artifact to publish.

## Versioning

- Tags use `vMAJOR.MINOR.PATCH` (for example `v1.0.0`), following Semantic
  Versioning 2.0.0.
- `MAJOR` changes break an existing deployment contract (removed files,
  incompatible Compose or Caddy requirements, mandatory manual migration).
- `MINOR` adds files, stacks, or documented capabilities without breaking
  existing deployments.
- `PATCH` fixes a file, script, placeholder, or documentation defect without
  changing the deployment contract.
- Tags are created on `main` after the CI checks pass; never move or reuse a
  published tag.

## Release Flow

1. Keep `main` green: the `verify`, `test`, and `privacy-audit` CI jobs must
   pass on the commit being released.
2. Update `CHANGELOG.md` in the same change as the release:
   - Rename `## [Unreleased]` to `## [X.Y.Z] — YYYY-MM-DD`.
   - Add a fresh `## [Unreleased]` section above it.
   - Summarize every changed file by chapter and note any database schema or
     manual upgrade step. Do not bump pinned image versions in the changelog
     table without a matching repository change.
3. Commit and push to `main` after review; merge the release pull request
   only when CI is green.
4. Create an annotated tag and push it:

   ```bash
   git tag -a vX.Y.Z -m "vX.Y.Z"
   git push origin vX.Y.Z
   ```

5. Draft the GitHub Release from that tag. The generated notes use the
   categories configured in `.github/release.yml`; keep the release body in
   sync with the matching `CHANGELOG.md` entry, including the pinned image
   table when a version changes.

## Packaging and Signing

There is currently no packaging or signing script in this repository. The
deliverable is the checked-out tree itself, so the existing scripts are the
release gate rather than a build pipeline:

- `.github/workflows/ci.yml` runs the syntax gate, ShellCheck on every shell
  script, `docker compose config` on every stack, `caddy validate` for both
  Caddyfiles, the secret-gate self-test, the placeholder audit, the privacy
  audit, and the repository tests.
- `scripts/privacy-audit.sh` is the dependency-free privacy gate. Run it
  locally before tagging; it must exit `0`.
- `docs/RELEASING.md` (this file) and `README.md` document the only commands
  needed to verify a checkout.
- `06-caddy-https/Dockerfile` builds the optional Tier-2 Caddy image locally
  from pinned upstream stages. It is a deployment input, not a release
  artifact.

If packaging or signing is added later, it must reuse the checks above, package
only tracked repository files, exclude local `.env` files and logs, and avoid
embedding personal paths, real hostnames, or keys. No release automation may
publish a package or move a tag without a green CI run and a matching
`CHANGELOG.md` entry.
