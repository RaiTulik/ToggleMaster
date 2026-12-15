output "cluster_name" {
  description = "Nome do cluster EKS."
  value       = module.eks.cluster_name
}

output "update_kubeconfig_command" {
  description = "Comando para configurar o kubectl."
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "argocd_port_forward_command" {
  description = "Comando para abrir a UI do ArgoCD em https://localhost:8080."
  value       = "kubectl -n argocd port-forward svc/argocd-server 8080:443"
}

output "rds_endpoints" {
  description = "Endpoints dos bancos PostgreSQL (auth, flag, targeting). Sem senhas."
  value       = module.rds.endpoints
}

output "redis_endpoint" {
  description = "Endpoint do Redis."
  value       = module.elasticache.endpoint
}

output "sqs_url" {
  description = "URL da fila SQS principal."
  value       = module.sqs.queue_url
}

output "dynamodb_table_name" {
  description = "Nome da tabela DynamoDB."
  value       = module.dynamodb.table_name
}

output "ecr_repository_urls" {
  description = "URLs dos repositorios ECR, por servico."
  value       = module.ecr.repository_urls
}
