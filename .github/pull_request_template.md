## Summary

<!-- What changed and why. Reference the chapter or file affected. -->

## Files changed

<!-- List added, modified, or removed files. Handbook content under 01-* to
     10-* should not change unless fixing a privacy leak, which must be noted
     in the PR body instead of rewriting the text. -->

## Verification

- [ ] `./scripts/privacy-audit.sh` exits `0`
- [ ] `.venv/bin/python -m unittest discover -s tests -v` passes
- [ ] CI `verify` job passes (syntax, Compose, Caddy, placeholder audit)
- [ ] No real addresses, hostnames, personal paths, or keys are included

## Changelog

- [ ] `CHANGELOG.md` `Unreleased` section updated, or no user-facing change
