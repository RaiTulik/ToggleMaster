locals {
  servicos = toset(["auth", "flag", "targeting"])

  # Raiz do repositorio (este modulo fica em terraform/modules/k8s-bootstrap).
  raiz_repo = "${path.module}/../../.."

  database_urls = {
    for s in local.servicos : s => format(
      "postgresql://%s:%s@%s:%d/%s?sslmode=require",
      var.bancos[s].username,
      var.bancos[s].password,
      var.bancos[s].host,
      var.bancos[s].port,
      var.bancos[s].db_name,
    )
  }
}

resource "kubernetes_namespace_v1" "togglemaster" {
  metadata {
    name = var.namespace
  }
}

# Chave mestra do auth-service (protege POST /admin/keys).
resource "random_password" "master_key" {
  length  = 48
  special = false
}

resource "kubernetes_secret_v1" "auth" {
  metadata {
    name      = "auth-secrets"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    DATABASE_URL = local.database_urls["auth"]
    MASTER_KEY   = random_password.master_key.result
  }
}

resource "kubernetes_secret_v1" "flag" {
  metadata {
    name      = "flag-secrets"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    DATABASE_URL = local.database_urls["flag"]
  }
}

resource "kubernetes_secret_v1" "targeting" {
  metadata {
    name      = "targeting-secrets"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    DATABASE_URL = local.database_urls["targeting"]
  }
}

# SERVICE_API_KEY fica em outro Secret (evaluation-api-key), criado pelo Job PostSync do ArgoCD.
resource "kubernetes_secret_v1" "evaluation" {
  metadata {
    name      = "evaluation-secrets"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    REDIS_URL = "redis://${var.redis_endpoint}:${var.redis_port}"
  }
}

resource "kubernetes_config_map_v1" "infra" {
  metadata {
    name      = "togglemaster-infra"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    AWS_SQS_URL = var.sqs_url
  }
}

# Senhas lidas pelos Jobs db-init via secretKeyRef (PGPASSWORD).
resource "kubernetes_secret_v1" "db_init" {
  metadata {
    name      = "db-init-credentials"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    for s in local.servicos : "${s}-password" => var.bancos[s].password
  }
}

# O RDS e privado: as tabelas sao criadas por Jobs dentro do cluster, com os init.sql de cada servico.
resource "kubernetes_config_map_v1" "db_init_sql" {
  for_each = local.servicos

  metadata {
    name      = "db-init-${each.key}-sql"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  data = {
    "init.sql" = file("${local.raiz_repo}/${each.key}-service/db/init.sql")
  }
}

resource "kubernetes_job_v1" "db_init" {
  for_each = local.servicos

  metadata {
    name      = "db-init-${each.key}"
    namespace = kubernetes_namespace_v1.togglemaster.metadata[0].name
  }

  spec {
    backoff_limit = 6

    template {
      metadata {
        labels = { app = "db-init-${each.key}" }
      }

      spec {
        restart_policy = "OnFailure"

        container {
          name    = "psql"
          image   = "postgres:16-alpine"
          command = ["psql", "-v", "ON_ERROR_STOP=1", "-f", "/sql/init.sql"]

          env {
            name  = "PGHOST"
            value = var.bancos[each.key].host
          }
          env {
            name  = "PGPORT"
            value = tostring(var.bancos[each.key].port)
          }
          env {
            name  = "PGUSER"
            value = var.bancos[each.key].username
          }
          env {
            name  = "PGDATABASE"
            value = var.bancos[each.key].db_name
          }
          env {
            name  = "PGSSLMODE"
            value = "require"
          }
          env {
            name = "PGPASSWORD"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.db_init.metadata[0].name
                key  = "${each.key}-password"
              }
            }
          }

          volume_mount {
            name       = "sql"
            mount_path = "/sql"
            read_only  = true
          }

          security_context {
            run_as_non_root            = true
            run_as_user                = 70
            allow_privilege_escalation = false
          }
        }

        volume {
          name = "sql"
          config_map {
            name = kubernetes_config_map_v1.db_init_sql[each.key].metadata[0].name
          }
        }
      }
    }
  }

  wait_for_completion = true

  timeouts {
    create = "10m"
    update = "10m"
  }
}
