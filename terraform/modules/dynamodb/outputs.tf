output "table_name" {
  description = "Nome da tabela."
  value       = aws_dynamodb_table.analytics.name
}
