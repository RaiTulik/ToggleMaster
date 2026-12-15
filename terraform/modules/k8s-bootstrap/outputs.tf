output "namespace" {
  description = "Namespace criado."
  value       = kubernetes_namespace_v1.togglemaster.metadata[0].name
}

output "db_init_jobs" {
  description = "Jobs de criacao das tabelas (concluidos quando o apply termina)."
  value       = [for j in kubernetes_job_v1.db_init : j.metadata[0].name]
}
