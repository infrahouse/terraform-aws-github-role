
module "test" {
  source         = "../../"
  gh_org_name    = "infrahouse"
  gh_org_id      = var.gh_org_id
  gh_repo_id     = var.gh_repo_id
  repo_name      = "test"
  subject_claims = var.subject_claims
}
