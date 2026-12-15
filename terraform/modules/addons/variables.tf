variable "gitops_repo_url" {
  description = "URL do repositorio Git observado pelo ArgoCD."
  type        = string
}

variable "gitops_revision" {
  description = "Branch, tag ou commit observado pelo ArgoCD."
  type        = string
}

variable "gitops_repo_username" {
  description = "Usuario do repositorio privado (opcional)."
  type        = string
  default     = ""
}

variable "gitops_repo_token" {
  description = "Token do repositorio privado (opcional)."
  type        = string
  default     = ""
  sensitive   = true
}

variable "ingress_nginx_chart_version" {
  description = "Versao do chart ingress-nginx."
  type        = string
  default     = "4.15.1"
}

variable "metrics_server_chart_version" {
  description = "Versao do chart metrics-server."
  type        = string
  default     = "3.14.0"
}

variable "argocd_chart_version" {
  description = "Versao do chart argo-cd."
  type        = string
  default     = "10.20.11"
}
