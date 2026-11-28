variable "role_name" {
  description = "Name of the role. If left unset, the role name will be `ih-tf-var.repo_name-github`."
  type        = string
  default     = null
}

variable "gh_org_name" {
  description = "GitHub organization name."
  type        = string
}

variable "gh_org_id" {
  description = <<-EOT
    Numeric ID of the GitHub organization, e.g. `121984263` for `infrahouse`. Find it with
    `gh api orgs/<gh_org_name> --jq .id`. When set, the immutable subject pattern pins the organization ID,
    `repo:<org>@<org_id>/<repo>@*:<claim>`, so a token from another repository in the same organization can't
    match it. Leave it `null` to keep the organization ID a wildcard. Accepts a number or a numeric string.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.gh_org_id == null ? true : can(regex("^[1-9][0-9]*$", var.gh_org_id))
    error_message = <<-EOT
      gh_org_id must be the numeric ID of the GitHub organization, not its name. Find it with
      "gh api orgs/<gh_org_name> --jq .id", or leave gh_org_id null. Got: ${jsonencode(var.gh_org_id)}
    EOT
  }
}

variable "repo_name" {
  description = "Repository name in GitHub. Without the organization part."
  type        = string
}

variable "max_session_duration" {
  description = "Maximum session duration in seconds for the IAM role."
  type        = number
  default     = 3600
}

variable "subject_claims" {
  description = <<-EOT
    Subject claim suffixes allowed to assume the role: the part of the OIDC `sub` claim after `repo:<org>/<repo>:`.
    The default `["*"]` lets any workflow in the repository assume it. Narrow it for a role with production
    access, e.g. `["ref:refs/heads/main"]` or `["environment:production"]`. A job that names an environment gets
    an `environment:<name>` subject, not a `ref:` one. The module matches each suffix in both the legacy and the
    immutable repository-name format.
  EOT
  type        = list(string)
  default     = ["*"]

  validation {
    condition = length(var.subject_claims) > 0 && alltrue([
      for claim in var.subject_claims : claim != "" && !startswith(claim, "repo:")
    ])
    error_message = <<-EOT
      subject_claims must be a non-empty list of claim suffixes such as "ref:refs/heads/main" or
      "environment:production", without the "repo:<org>/<repo>:" prefix (the module adds it). Use ["*"] to allow
      any workflow in the repository. Got: ${jsonencode(var.subject_claims)}
    EOT
  }
}
