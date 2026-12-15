output "endpoints" {
  description = "Endereco (host) de cada banco, por servico (auth, flag, targeting)."
  value       = { for k, v in aws_db_instance.this : k => v.address }
}

output "bancos" {
  description = "Conexao de cada banco por servico. Contem a senha, por isso e sensivel."
  sensitive   = true
  value = {
    for k, v in aws_db_instance.this : k => {
      host     = v.address
      port     = v.port
      db_name  = v.db_name
      username = v.username
      password = random_password.db[k].result
    }
  }
}
