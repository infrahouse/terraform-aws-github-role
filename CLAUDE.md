# CLAUDE.md

## First Steps

**Your first tool call in this repository MUST be reading .claude/CODING_STANDARD.md.
Do not read any other files, search, or take any actions until you have read it.**
This contains InfraHouse's comprehensive coding standards for Terraform, Python, and general formatting rules.

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this module does

A small Terraform module published to the registry as `infrahouse/github-role/aws`. It creates a single
`aws_iam_role` whose trust policy lets a GitHub Actions runner in a specific `gh_org_name/repo_name`
assume it via OIDC (`sts:AssumeRoleWithWebIdentity`). It attaches **no** permission policies — consumers
attach their own policies to the returned role (`github_role_name` / `github_role_arn` outputs).

The trust relationship depends on a pre-existing GitHub OIDC provider in the AWS account, looked up via
`data.aws_iam_openid_connect_provider.github` (URL `https://token.actions.githubusercontent.com`). This is
not created here — it comes from `terraform-aws-gh-identity-provider`, set up once per account.

The whole module is essentially `main.tf` (the role) + `data_sources.tf` (the OIDC lookup and trust policy
document). `variables.tf`, `outputs.tf`, `locals.tf`, `terraform.tf` are the standard surrounding files.

`examples/basic` and `examples/least-privilege` are runnable examples that consume the **published** module
from `registry.infrahouse.com` (not `source = "../../"` — that's what `test_data/` is for). `docs/` is the
MkDocs site published to GitHub Pages by `.github/workflows/docs.yml`.

## Common commands

```bash
make bootstrap     # install hooks + Python deps (pip install -r requirements.txt)
make lint          # black --check tests + terraform fmt -check -recursive
make format        # terraform fmt -recursive + black tests
make docs          # regenerate the terraform-docs section of README.md
make test-clean    # run tests against real AWS, then destroy (run this before a PR)
make test-keep     # run tests but keep AWS resources for debugging (TEST_FILTER, default aws-6)
make test          # bare `pytest -xvvs tests` (no AWS args; this is what CI runs)
make release-patch # CHANGELOG + version bump + tag (also release-minor / release-major)
```

Run a single test case:
```bash
pytest -xvvs --aws-region=us-west-2 --test-role-arn=<arn> \
  "tests/test_module.py::test_module_aws_versions[aws-6]"
```

Build the documentation site locally:
```bash
mkdocs serve   # or: mkdocs build --strict, which is what the docs workflow runs
```

## Testing model

Tests are pytest using `pytest-infrahouse` fixtures and **provision real AWS infrastructure** — they need
valid AWS credentials. The fixtures `aws_region`, `test_role_arn`, `keep_after`, `boto3_session` come from
the plugin and are supplied via the `--aws-region` / `--test-role-arn` / `--keep-after` CLI flags (see the
Makefile for the default region `us-west-2` and test role).

`tests/test_module.py::test_module_aws_versions` is parametrized over AWS provider versions `~> 5.11` and
`~> 6.0` (test ids `aws-5` / `aws-6`). To do this it **rewrites `test_data/test_module/terraform.tf` and
`terraform.tfvars` and deletes `.terraform.lock.hcl`** on each run — so those files under
`test_data/test_module/` are generated, not hand-authored. `test_data/test_module/main.tf` invokes the root
module via `source = "../../"`. The test applies the config, then asserts via boto3 that the role exists,
is named `ih-tf-test-github`, and that its trust policy carries both subject-claim patterns.

All tests share that directory through `prepare_test_module()`, which also writes `subject_claims` into
`terraform.tfvars` when a test passes it. `test_subject_claims_narrowed` applies with two claims and checks
both name formats for each; `test_subject_claims_rejects_full_subject` only runs `terraform plan` and expects
the variable's validation error. `gh_org_id` and `gh_repo_id` follow the same pattern:
`test_gh_ids_pin_immutable_pattern` applies with the organization ID alone and with both IDs (as strings and as
numbers) and checks the exact patterns, and `test_gh_ids_rejected` runs `terraform plan` with bad values and with
`gh_repo_id` but no `gh_org_id`, expecting the validation or precondition error. After a local run,
`git checkout test_data/test_module/terraform.tfvars` restores the tracked copy.

## Versioning

The module version is stamped in every place listed in `.bumpversion.cfg`: `locals.tf` (`module_version`,
which becomes a tag on the role), `README.md`, `docs/index.md`, `docs/getting-started.md`,
`docs/examples.md`, and both `examples/*/main.tf`. Don't edit any of them by hand — run
`make release-patch` (or `release-minor` / `release-major`), which updates `CHANGELOG.md` with git-cliff,
runs `bumpversion`, commits, and tags. Pushing the tag triggers `.github/workflows/release.yml`
(GitHub Release) and `terraform-CD.yml` (registry publish).

Every new module-version string you add to docs or examples must get a matching `[bumpversion:file:...]`
section, otherwise it goes stale.

## Conventions and automation

- **Commit messages must be Conventional Commits** — enforced by `hooks/commit-msg`. Types: feat, fix,
  docs, style, refactor, perf, test, build, ci, chore, revert, security (optional `!` for breaking).
- `make install-hooks` (run automatically by `make help`) symlinks `hooks/pre-commit`. The pre-commit hook
  enforces `terraform fmt`, regenerates `README.md` via `terraform-docs` (staging it), and requires every
  file to end with a newline.
- **README inputs/outputs/resources tables are generated by terraform-docs** (config in
  `.terraform-docs.yml`). Edit variable/output descriptions in the `.tf` files, not the tables.
- **Adding a docs page means updating the `nav:` in `mkdocs.yml`** — `mkdocs build --strict` (what the docs
  workflow runs) fails on unlisted pages and broken internal links.
- `CHANGELOG.md` is generated by git-cliff from Conventional Commit messages; `docs/changelog.md` is a
  symlink to it.
- Max line length 120; all files end with a newline (see `.claude/CODING_STANDARD.md`).
- `hooks/*` and `.claude/CODING_STANDARD.md` are **managed externally** by the `infrahouse/github-control`
  repo and will be overwritten — change them there, not here.
