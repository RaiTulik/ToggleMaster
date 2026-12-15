variable "namespace" {
  description = "Namespace dos servicos."
  type        = string
  default     = "togglemaster"
}

variable "bancos" {
  description = "Conexao de cada banco (auth, flag, targeting), vinda do modulo rds."
  sensitive   = true
  type = map(object({
    host     = string
    port     = number
    db_name  = string
    username = string
    password = string
  }))
}

variable "redis_endpoint" {
  description = "Endereco do Redis."
  type        = string
}

variable "redis_port" {
  description = "Porta do Redis."
  type        = number
}

variable "sqs_url" {
  description = "URL da fila SQS principal."
  type        = string
}
