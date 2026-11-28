## Data Sources
locals {
  gha_hostname = "token.actions.githubusercontent.com"

  # StringLike's "*" also matches "/", "@" and ":". A wildcard org ID lets a subject from another repository in
  # the organization match; a wildcard repo ID lets a subject from this repository match with a made-up trailing
  # claim, e.g. an environment named "x:ref:refs/heads/main". Pinning both leaves no wildcard before the claim.
  # Without gh_org_id and gh_repo_id the patterns stay "@*", exactly as in 1.6.0.
  gh_org_id_pattern  = var.gh_org_id == null ? "*" : var.gh_org_id
  gh_repo_id_pattern = var.gh_repo_id == null ? "*" : var.gh_repo_id

  # Every allowed claim suffix in both repository-name formats:
  # - legacy, with mutable org/repo names: repo:<org>/<repo>:<claim>
  # - immutable, mandatory for new/renamed repos from 2026-07-15. GitHub injects numeric org/repo IDs after an
  #   "@": repo:<org>@<org_id>/<repo>@<repo_id>:<claim>
  subject_patterns = flatten([
    for claim in var.subject_claims : [
      "repo:${var.gh_org_name}/${var.repo_name}:${claim}",
      "repo:${var.gh_org_name}@${local.gh_org_id_pattern}/${var.repo_name}@${local.gh_repo_id_pattern}:${claim}",
    ]
  ])
}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://${local.gha_hostname}"
}

data "aws_iam_policy_document" "github-trust" {
  # A cross-variable check can't live in a validation block while the module supports Terraform < 1.9.
  lifecycle {
    precondition {
      condition     = var.gh_repo_id == null ? true : var.gh_org_id != null
      error_message = <<-EOT
        gh_repo_id is set but gh_org_id is not. With the organization ID still a wildcard, the "*" before the
        repository name also matches "/", "@" and ":", so pinning only the repository ID leaves the pattern open.
        Set gh_org_id as well: "gh api users/<gh_org_name> --jq .id".
      EOT
    }
  }

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type = "Federated"
      identifiers = [
        data.aws_iam_openid_connect_provider.github.arn
      ]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.gha_hostname}:aud"
      values = [
        "sts.amazonaws.com"
      ]
    }
    condition {
      test     = "StringLike"
      variable = "${local.gha_hostname}:sub"
      values   = local.subject_patterns
    }
  }
}
