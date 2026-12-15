variable "services" {
  description = "Servicos que ganham um repositorio ECR togglemaster/<servico>."
  type        = list(string)
  default = [
    "auth-service",
    "flag-service",
    "targeting-service",
    "evaluation-service",
    "analytics-service",
  ]
}
