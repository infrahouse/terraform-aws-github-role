variable "region" {}
variable "role_arn" {
  default = null
}
variable "subject_claims" {
  type    = list(string)
  default = ["*"]
}
# Untyped, so a test can pass the ID as a number or a string and exercise the module's conversion.
variable "gh_org_id" {
  default = null
}
