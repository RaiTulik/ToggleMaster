variable "name" {
  description = "Prefixo dos nomes (nome do cluster)."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR da VPC."
  type        = string
}

variable "enable_nat_gateway" {
  description = "Cria NAT Gateway para as subnets privadas (tem custo)."
  type        = bool
  default     = false
}
