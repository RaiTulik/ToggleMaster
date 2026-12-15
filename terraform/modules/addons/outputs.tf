output "applications" {
  description = "Applications do ArgoCD criadas."
  value       = [for f in sort(tolist(local.applications)) : trimsuffix(trimprefix(f, "application-"), ".yaml")]
}
