## Data Sources
locals {
  gha_hostname = "token.actions.githubusercontent.com"

  # StringLike's "*" also matches "/", "@" and ":", so with a wildcard org ID a subject from another repository
  # in the organization can match when its trailing claim contains "/<repo>@...:". Pinning the org ID makes the
  # repository name after "@<org_id>/" literal, and repository names can't contain "@". Without gh_org_id the
  # pattern stays "@*", exactly as in 1.6.0.
  gh_org_id_pattern = var.gh_org_id == null ? "*" : var.gh_org_id

  # Every allowed claim suffix in both repository-name formats:
  # - legacy, with mutable org/repo names: repo:<org>/<repo>:<claim>
  # - immutable, mandatory for new/renamed repos from 2026-07-15. GitHub injects numeric org/repo IDs after an
  #   "@": repo:<org>@<org_id>/<repo>@<repo_id>:<claim>
  subject_patterns = flatten([
    for claim in var.subject_claims : [
      "repo:${var.gh_org_name}/${var.repo_name}:${claim}",
      "repo:${var.gh_org_name}@${local.gh_org_id_pattern}/${var.repo_name}@*:${claim}",
    ]
  ])
}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://${local.gha_hostname}"
}

data "aws_iam_policy_document" "github-trust" {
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
