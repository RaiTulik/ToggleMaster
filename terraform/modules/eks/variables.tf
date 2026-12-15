variable "cluster_name" {
  description = "Nome do cluster EKS."
  type        = string
}

variable "kubernetes_version" {
  description = "Versao do Kubernetes."
  type        = string
}

variable "lab_role_name" {
  description = "Nome da role IAM existente do AWS Academy."
  type        = string
}

variable "public_subnet_ids" {
  description = "Subnets publicas onde ficam os nos."
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Subnets privadas associadas ao cluster."
  type        = list(string)
}

variable "node_instance_type" {
  description = "Tipo de instancia dos nos."
  type        = string
}

variable "node_desired_size" {
  description = "Quantidade desejada de nos."
  type        = number
}

variable "node_min_size" {
  description = "Quantidade minima de nos."
  type        = number
}

variable "node_max_size" {
  description = "Quantidade maxima de nos."
  type        = number
}
