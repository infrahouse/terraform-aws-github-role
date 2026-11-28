variable "region" {}
variable "role_arn" {
  default = null
}
variable "subject_claims" {
  type    = list(string)
  default = ["*"]
}
# Untyped, so a test can pass the IDs as numbers or strings and exercise the module's conversion.
variable "gh_org_id" {
  default = null
}
variable "gh_repo_id" {
  default = null
}
