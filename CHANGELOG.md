# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **`LICENSE`: MIT.** The catalog was public with no licence file, which GitHub
  reports as unclassified and a caller could not rely on. Callers copy workflow
  YAML into their own repositories, so the permissive term is the one that makes
  that copying legal without a conversation.


## [v1.4.1] - 2026-12-23

### Fixed
- **`protection-audit.yml`**: quote the `protection_token` input description
  so the colon in `Administration: Read-only` parses cleanly as YAML.

## [v1.4.0] - 2026-12-23

### Changed
- **`protection-audit.yml` audits repository rulesets instead of classic branch protection**:
  the classic `GET /repos/{owner}/{repo}/branches/{branch}/protection` endpoint
  returns HTTP 404 on repositories protected solely by rulesets. The contract
  schema is now `{branch_ruleset: {include, rules}, tag_ruleset: {include, rules}}`.
  Both branch and tag rulesets are fetched by `id` (never trusting the listing
  endpoint alone), checked for `enforcement == "active"` and matching
  `conditions.ref_name` patterns (including non-matching exclusions), and both
  checks run before exiting so one failure does not hide the other. Drift errors
  name the ruleset(s), ID(s), missing/extra rules, and remediation steps.
- **`protection-audit.yml` tries `github.token` (`contents: read`) by default**
  instead of skipping immediately when `protection_token` is unset, and surfaces
  HTTP status/message on API errors instead of failing silently with `curl -sf`.
  When `github.token` lacks ruleset read access (HTTP 401/403), the warning names
  the exact fine-grained PAT permission (`Administration: Read-only`) and secret
  (`PROTECTION_AUDIT_TOKEN`).

## [v1.3.0] - 2026-12-21

### Fixed
- **`staging-gate.yml` requests `checks: read` and paginates `check-runs`**:
  rules-only PRs call `GET /repos/{owner}/{repo}/commits/{ref}/check-runs`,
  which failed with HTTP 403 (`Resource not accessible by integration`) when
  `GITHUB_TOKEN` lacked `checks: read`. The workflow now declares `checks: read`
  (callers must grant it too) and paginates the response with `--paginate`.
- **`ots.yml` surfaces rule-violation push failures (`#17`) and makes
  `btc_getblock_key` optional with a warning (`#15`)**, plus adds the `force`
  `workflow_dispatch` input (`#15`).

### Fixed
- **`sast.yml` works for private callers**: CodeQL reads its own workflow run
  to report status, which a private repository does not grant implicitly, so
  the analyzer failed as a configuration error. The reusable workflow now
  requests `actions: read`.

### Fixed
- **`task-gate.yml` can read the private tracker.** The tracker holds tasks for
  private repositories, so it is private; a caller outside it now supplies the
  `tasks_token` secret (fine-grained PAT, `contents:read` on `Tasks`), while the
  tracker itself passes its own `GITHUB_TOKEN`. The workflow header says so.

### Changed
- **`AGENTS.md` carries the ruleset marker** (`ruleset: 2`, `class: content`),
  so `repo-audit.sh` can tell this repository's state instead of reporting it
  as unversioned. Content class: there is no runtime to stage.

### Added
- **`task-gate.yml`**: the reusable commit gate. Every commit must name an open
  task with a `Refs: T-XXXX` trailer and a touched `docs/plans/*.md` must keep
  an honest header. The rule is `tasks.core.gate` from the public `Tasks`
  tracker, checked out at the ref the caller names, so the hook and CI cannot
  drift; statuses come from the signed nightly journal, so CI needs no
  credentials and a task born since the last export is *unknown* rather than
  fatal (`--allow-unknown`). Closed task ids are still refused.
- **`staging-gate.yml`**: required status check that refuses to let a PR reach
  `main` without proof that *this* head SHA ran on staging — a successful
  `staging` Deployment record plus a `staging-evidence` artifact. Two bypasses
  are computed from the diff, never asserted by a human: docs-only, and
  rules-only (agent rules/skills, proven by `context-budget`/`rules-stage`
  check runs instead of an image deploy). A later commit cannot inherit an
  earlier commit's proof, because the check is keyed to the SHA.
- **`changelog-guard.yml`**: the release precheck only proves a `CHANGELOG`
  section exists at tag time — long after the author forgot what changed. This
  moves the obligation to the PR that makes the change, with `skip-changelog`
  as the labelled escape hatch.
- **`rollback.yml`**: restores a previous release by resolving its tag to an
  immutable digest, and marks the release being escaped from as failed so
  `last_good` can never promote it later. `main` is not rolled back — the bad
  change still needs a follow-up commit or the next release re-ships it.
- **`scripts/last-good.sh`**: derives the rollback target from production
  Deployment history (successful, soaked, never marked failed) instead of
  "previously running", which after a manual rollback is the broken version.

### Changed
- **`deploy.yml` now records where it deployed**: `environment` became a
  required input and the job runs under it, so staging deploys produce the
  Deployment record the gate trusts and production deploys produce the history
  `last_good.sh` reads. `evidence: true` uploads `staging-evidence.json`
  (SHA, digest, target, timestamp) — the second half of staging proof.
  Recording had to be explicit: without `environment:` GitHub stores no
  deployment at all, which is why neither gate nor rollback could be built
  before.
- **The catalog now audits itself**: a `protection-expected.json` contract and
  a weekly self-audit stub. Every consumer pins `@v1`; a weakened `main` here
  would widen the blast radius of all of them at once, and it was the one
  repository with no contract.
- **`protection-audit.yml` projects `required_status_checks`**: the contract
  could previously drift by deleting the one setting that actually blocks a
  merge, and the audit would still report no drift. Contexts are sorted on
  both sides; `expected_path` lets a caller audit a class-specific contract.

## [v1.1] - 2026-11-29

### Fixed
- **`protection-audit.yml` could never verify a tag ruleset**: the selector
  read `conditions.ref_name` from `GET /repos/{repo}/rulesets`, whose list
  payload carries only `id`/`name`/`target`/`enforcement` — so every consumer
  with an active `protect-release-tags` ruleset was reported as unprotected.
  Selection now goes by target and the ref pattern is checked on the ruleset
  fetched by id, where `conditions` are real. The defect stayed invisible
  while the job exited early with a warning for want of the admin PAT.
  Verified against all seven consumers before tagging.

### Added
- `sast.yml`: reusable CodeQL static analysis — first-party SAST, free on
  the organization's public-by-design repositories, with taint-flow
  analysis beyond AST-lint reach. Callers pass a JSON language array.
- `scan-cron.yml`: reusable post-deploy CVE drift detector — re-scans the
  currently deployed image digests on the caller's cron schedule; a red
  run is a patch-release signal, never a blocker for the running deploy
  (container-build scans once at build time; CVEs published later were
  previously invisible until the next tag).
- `protection-audit.yml`: reusable configuration-drift auditor — diffs the
  actual main-branch protection and release-tag ruleset against the
  caller-committed `.github/protection-expected.json` and goes red on
  drift; reads via a dedicated read-only fine-grained PAT passed as an
  optional secret (warns, not fails, until provisioned).
- `container-build.yml`: `image_digest` output — the Sigstore provenance
  attestation moved to the CALLER side (`actions/attest-build-provenance`
  job after `build`): `id-token` cannot be granted inside a reusable
  workflow, so the signing right and the signing step both live where the
  build is ordered. buildx's in-index provenance stays what it always was
  — unsigned and unverifiable; the GitHub attestation store entry is the
  evidence `deploy.yml` verifies before any host is touched. Callers add
  an `attest` job with `id-token: write` + `attestations: write` and
  `attestations: read` on deploy-calling jobs.
- `container-build.yml`: full-severity Trivy report as a 30-day artifact
  next to every pushed build — the CRITICAL-only gate stays narrow by
  design, but HIGH/MEDIUM findings now stay reachable without re-running
  anything.
- `timeout-minutes` on every catalog job (build 30, deploy 10, ots 30,
  precheck 10, mirror 5) — a hung oracle or a stuck push must cost a
  bounded amount of runner minutes.

### Changed
- `deploy.yml`: build-provenance verification (`gh attestation verify`)
  between digest resolution and the SSH step — a substituted or
  unattested digest fails closed before anything reaches a host.
- `deploy.yml`, `mirror.yml`: SSH key material now arrives via `env:`
  instead of `${{ secrets.* }}` interpolation inside `run` bodies — the
  script text is static, so secret contents can never alter the executed
  command line (script-injection hardening).

### Fixed
- Catalog callers: `deploy.yml` previously ran on `ubuntu-latest`; the
  whole catalog now pins `ubuntu-24.04` except `ots.yml` (whose pipx
  install path was validated on `ubuntu-latest`).

## [Unreleased]

### Fixed
- `ots.yml`: pending-attestation proofs no longer deadlock the daily cron.
  The verify gate is strict about confirmed proofs but tolerates a proof
  that is still awaiting its Bitcoin confirmation while it is young: the
  proof rides the push (so a later cron can upgrade it — the designed
  path), and only a proof pending for a week or more goes red ("the
  calendar lost the submission; re-stamp"). Previously a lost calendar
  submission red-locked the loop forever: the pending proof could never
  reach `main`, so nothing could ever upgrade it.

## [Unreleased]

### Fixed
- `scan-cron.yml`: the re-scan now checks out the caller's tree, so the
  repository's own Trivy policy (`trivy.yaml` → `.trivyignore.yaml` with
  dated suppressions for prebuilt binaries) applies. Without it the scan
  flagged findings the build gate deliberately suppresses, turning the
  drift signal into permanent noise (Agent's `:latest` red-flagged a
  suppression that self-expires in 2027).

## [v1.1.3] - 2026-11-24

### Fixed
- `container-build.yml`: dropped `--skip-java-db-update` from the Trivy
  gate one release after introducing it — trivy hard-fails the very
  first image scan on a cold cache when the flag is set ("the first run
  cannot skip downloading the Java DB"), and every hosted runner is
  cold, so the gate never got as far as scanning. The buildx prune
  merged in v1.1.2 is what actually frees the runner disk the scan
  needs; the Java DB now downloads on every scan, as it must.

## [v1.1.2] - 2026-11-23

### Fixed
- `container-build.yml`: the Trivy gate intermittently failed on pushed
  refs because hosted runners run out of disk mid-scan — the layer cache
  rides on `cache-to: type=gha`, so the local buildx cache left after the
  push is dead weight that trivy's DB downloads land on top of; the scan
  step now prunes the local buildx cache first, and a red scan again means
  a real finding rather than runner disk exhaustion.
- `container-build.yml`: ~~the Trivy scan now passes
  `--skip-java-db-update`~~ — reverted in v1.1.3: the flag makes trivy
  hard-fail the first scan on a cold runner, which is every hosted
  runner; see v1.1.3 for the full story. The prune above is the part
  of this release that actually fixed the disk exhaustion.

## [v1.1.1] - 2026-11-23

### Fixed
- `release-precheck.yml`: the tag-signature gate failed on every
  tag-triggered run because `actions/checkout` rewrites the triggering
  tag ref to the peeled commit, leaving `git tag -v` with a plain
  commit object ("cannot verify a non-tag object"); the ref is now
  force re-fetched from origin so the check verifies the annotated,
  signed tag object.

## [v1.1.0] - 2026-11-22

### Added
- `container-build.yml`: reusable canonical GHCR image build — lowercase
  name normalization, GHA layer cache, provenance + SBOM attestations,
  and a severity-gated Trivy scan (default CRITICAL) on pushed refs.
- `release-precheck.yml`: reusable production-release gate — strict
  SemVer validation, CHANGELOG section check, SSH tag-signature
  verification against the caller's `.allowed_signers`, and ancestry
  proof that the tag descends from the production branch.

## [v1.0.0] - 2026-11-19

### Added
- `mirror.yml`: reusable full-ref push mirror to a bare git-server repository
  over a dedicated push-only, forced-command-pinned SSH key.
- `ots.yml`: reusable daily OpenTimestamps upgrade + verify with
  dual-oracle (bitcoinrpc.xyz + GetBlock) block-header cross-check; single
  oracle outage degrades to warning, divergence is a hard failure.
- `deploy.yml`: reusable digest-pinned rootless quadlet deploy delegating
  capture/rollback/self-check to the target host's `deploy-service`
  forced-command wrapper.
- Public zero-secrets repository baseline: README (EN/RU), SECURITY.md with
  OpenTimestamps verification instructions, AGENTS.md project rules,
  `.allowed_signers`, `.githooks/`, and bilingual `docs/` layout.
- Signed annotated tag `v1` as the stable pin for all callers.