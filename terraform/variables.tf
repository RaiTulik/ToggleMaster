variable "region" {
  description = "Regiao AWS (o AWS Academy usa us-east-1)."
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Nome do cluster EKS."
  type        = string
  default     = "togglemaster"
}

variable "kubernetes_version" {
  description = "Versao do Kubernetes do EKS."
  type        = string
  default     = "1.32"
}

variable "lab_role_name" {
  description = "Nome da role IAM pre-existente do AWS Academy, usada pelo cluster e pelos nos."
  type        = string
  default     = "LabRole"
}

variable "vpc_cidr" {
  description = "CIDR da VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "enable_nat_gateway" {
  description = "Cria NAT Gateway (tem custo por hora). Desligado por padrao: os nos ficam em subnets publicas."
  type        = bool
  default     = false
}

variable "node_instance_type" {
  description = "Tipo de instancia dos nos do EKS."
  type        = string
  default     = "t3.medium"
}

variable "node_desired_size" {
  description = "Quantidade desejada de nos."
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Quantidade minima de nos."
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Quantidade maxima de nos."
  type        = number
  default     = 3
}

variable "gitops_repo_url" {
  description = "URL do repositorio Git que o ArgoCD observa (pastas gitops/). Obrigatoria."
  type        = string
}

variable "gitops_revision" {
  description = "Branch, tag ou commit que o ArgoCD observa."
  type        = string
  default     = "main"
}

variable "gitops_repo_username" {
  description = "Usuario do repositorio privado (opcional). Passe por TF_VAR_gitops_repo_username."
  type        = string
  default     = ""
}

variable "gitops_repo_token" {
  description = "Token de acesso ao repositorio privado (opcional). Passe por TF_VAR_gitops_repo_token, nunca em arquivo."
  type        = string
  default     = ""
  sensitive   = true
}
