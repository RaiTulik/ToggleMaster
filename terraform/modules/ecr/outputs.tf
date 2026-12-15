output "repository_urls" {
  description = "URL de cada repositorio, por servico."
  value       = { for k, v in aws_ecr_repository.this : k => v.repository_url }
}
