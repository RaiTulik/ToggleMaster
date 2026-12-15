output "queue_url" {
  description = "URL da fila principal."
  value       = aws_sqs_queue.events.url
}

output "dlq_url" {
  description = "URL da fila de mensagens mortas."
  value       = aws_sqs_queue.dlq.url
}
