variable "queue_name" {
  description = "Nome da fila principal (a DLQ recebe o sufixo -dlq)."
  type        = string
  default     = "togglemaster-events"
}
