variable "name" {
  description = "Prefixo dos nomes (nome do cluster)."
  type        = string
}

variable "vpc_id" {
  description = "ID da VPC."
  type        = string
}

variable "private_subnet_ids" {
  description = "Subnets privadas do subnet group."
  type        = list(string)
}

variable "cluster_security_group_id" {
  description = "Security group do cluster EKS autorizado a acessar a porta 6379."
  type        = string
}
