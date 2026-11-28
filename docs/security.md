# Security

OIDC removes the biggest risk of CI/CD credentials — long-lived access keys stored as repository secrets.
What is left to get right is *how much* the short-lived credentials may do.

## Grant Least Privilege

The module attaches no policies on purpose. Add only what the workflow needs:

```hcl
data "aws_iam_policy_document" "artifacts" {
  statement {
    actions   = ["s3:PutObject"]
    resources = ["arn:aws:s3:::release-artifacts/website/*"]
  }
}

resource "aws_iam_role_policy" "artifacts" {
  name   = "publish-artifacts"
  role   = module.github_role.github_role_name
  policy = data.aws_iam_policy_document.artifacts.json
}
```

!!! danger
    Do not attach `AdministratorAccess`. Anyone who can merge — or run a workflow — in the repository then
    effectively owns the AWS account.

## Narrow the Subject Claim

By default the trust policy matches `repo:<org>/<repo>:*`, so any branch, tag, or pull request workflow
**in that repository** can assume the role: the effective boundary is "anyone with push access", not
"whatever ships through the default branch". That is fine for a role that reads state or runs
`terraform plan`. For a role with production permissions (pushing images, updating services, applying
infrastructure), narrow it with `subject_claims`:

```hcl
module "github_role" {
  # source and version as in Getting Started
  gh_org_name    = "infrahouse"
  repo_name      = "my-service"
  subject_claims = ["ref:refs/heads/main"]
}
```

- `ref:refs/heads/main` admits only workflows running on `main`, so getting access means getting a change
  merged. Pair it with branch protection that requires review.
- `environment:production` is checked by GitHub before it issues the token, so it composes with the
  environment's
  [deployment protection rules](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments):
  a deployment branch policy, and required reviewers where your GitHub plan offers them. Without such rules,
  a job on any branch can name the environment, which makes it weaker than `ref:refs/heads/main`.

The claim a job sends depends on how it runs; see [Configuration](configuration.md#subject_claims).

A narrowed claim only holds for repositories that send immutable subjects if `gh_org_id` and `gh_repo_id` are
set; see [Pin the Organization and Repository IDs](#pin-the-organization-and-repository-ids).

Plan around what the trust policy allows:

- **One role per repository.** Never share a role between repositories with different blast radii.
- **One role per environment.** Separate `staging` and `production` roles, ideally in separate AWS accounts.
- **Protect the apply path.** Narrow `subject_claims`, and use branch protection on `main` and
  [GitHub environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
  with protection rules, so privileged workflows need human approval.
- **Review workflow changes like IAM changes.** A pull request that edits `.github/workflows/` can use every
  permission the role has.

Workflows triggered by `pull_request` from a **fork** do not receive an OIDC token, so forks cannot assume
the role. Be careful with `pull_request_target`, which runs with the base repository's permissions.

## Pin the Organization and Repository IDs

Set `gh_org_id` and `gh_repo_id` on every role, and above all on a role with narrowed `subject_claims`.

Without them, the immutable subject pattern is `repo:<org>@*/<repo>@*:<claim>`. IAM's `StringLike` `*` matches
any characters, including `/`, `@` and `:`, so each `*` before the claim can absorb part of a made-up trailing
claim, such as an environment name. GitHub's documentation doesn't list the characters an environment name may
contain, and a job can name an environment that doesn't exist yet: GitHub creates it with no protection rules.
So don't count on a strange environment name being refused.

**Organization ID wildcard: another repository's subject matches.** Take a role for `infrahouse/deploy` with
`subject_claims = ["environment:production"]`:

```text
pattern:  repo:infrahouse@*/deploy@*:environment:production
subject:  repo:infrahouse@121984263/sandbox@555:environment:x/deploy@1:environment:production
```

The first `*` matches `121984263/sandbox@555:environment:x` and the second matches `1`, so a job in
`infrahouse/sandbox` gets the `deploy` role. `gh_org_id` closes this: after `@121984263/` the repository name is
literal, and repository names can't contain `@`.

**Repository ID wildcard: a made-up claim in the same repository matches.** With only `gh_org_id` set, a role
narrowed to `main` still has a `*` before the claim:

```text
pattern:  repo:infrahouse@121984263/deploy@*:ref:refs/heads/main
subject:  repo:infrahouse@121984263/deploy@67890:environment:x:ref:refs/heads/main
```

The `*` matches `67890:environment:x`, so a job on any branch that names the environment
`x:ref:refs/heads/main` assumes a role meant for `main` only. The same trick gets past the reviewers on a
protected `production` environment, with an environment named `x:environment:production`. `gh_repo_id` closes
this: `repo:infrahouse@121984263/deploy@67890:ref:refs/heads/main` has no wildcard before the claim.

The legacy pattern, `repo:<org>/<repo>:<claim>`, has no wildcard before the claim, so neither gap applies to it.

The point of pinning is to remove these wildcards, not to stop a repository name from being reused: the legacy
pattern still matches by name.

Both IDs are fixed values you look up once. The module does not query GitHub:

```bash
gh api users/infrahouse --jq .id                  # owner ID; works for organizations and user accounts
gh api repos/infrahouse/deploy --jq .id           # repository ID
```

```hcl
module "github_role" {
  # source and version as in Getting Started
  gh_org_name    = "infrahouse"
  gh_org_id      = "121984263"
  repo_name      = "deploy"
  gh_repo_id     = "67890"
  subject_claims = ["ref:refs/heads/main"]
}
```

`gh_repo_id` requires `gh_org_id`: with the organization ID still a wildcard the pattern stays open, so the plan
fails. Both default to `null`, which keeps the 1.6.0 trust policy, so existing roles don't change until you set
them. See [Configuration](configuration.md#gh_org_id).

## Watch the Policies You Attach

The module does not expose a `permissions_boundary` argument, so the guardrail is the set of policies you
attach. Keep them:

- **Resource-scoped** — name buckets, tables, and repositories explicitly instead of `"*"`
- **Versioned** — define them with `aws_iam_policy_document` in the same repository, so every permission
  change goes through review
- **Free of privilege escalation** — `iam:*`, `sts:AssumeRole` on broad resources, or `lambda:UpdateFunction*`
  on privileged functions let a workflow grant itself more than you intended

If your governance requires a permissions boundary on CI/CD roles, manage such roles outside this module.

## Keep Sessions Short

`max_session_duration` defaults to one hour. Longer sessions mean a leaked token stays useful longer — raise
it only for jobs that need it, and consider a dedicated role for those jobs.

## Repository Renames and Immutable Claims

GitHub is moving to immutable subject claims (`repo:org@<org_id>/repo@<repo_id>:*`) so that renaming a
repository does not silently transfer access. This module trusts both the legacy and immutable formats.
The legacy pattern matches by name, so a *new* repository created with a previously used name in the same
organization can match it — delete roles for repositories you retire. A repository that is deleted and
recreated gets a new ID, so a role with `gh_repo_id` stops matching its immutable subjects until you update the
ID.

## Audit Who Used the Role

Every assumption shows up in CloudTrail as `AssumeRoleWithWebIdentity`. The event records the token's
subject, which tells you the exact repository, ref, and workflow:

```bash
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity \
  --query 'Events[].CloudTrailEvent' --output text | jq -r '.userIdentity.userName'
```

Find all roles this module created in an account:

```bash
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=created_by_module,Values=infrahouse/github-role/aws \
  --resource-type-filters iam:role
```

Review those roles periodically: remove roles for archived repositories and trim policies that grew during
incidents.

## Reporting a Vulnerability

Found a security issue in this module? See
[SECURITY.md](https://github.com/infrahouse/terraform-aws-github-role/blob/main/SECURITY.md) for how to
report it privately.
