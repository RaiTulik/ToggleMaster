locals {
  bancos = {
    auth      = "auth_db"
    flag      = "flags_db"
    targeting = "targeting_db"
  }
  usuario = "togglemaster"
}

# special = false evita caracteres que quebrariam a DATABASE_URL.
resource "random_password" "db" {
  for_each = local.bancos

  length  = 24
  special = false
}

resource "aws_db_subnet_group" "this" {
  name       = "${var.name}-rds"
  subnet_ids = var.private_subnet_ids

  tags = { Name = "${var.name}-rds" }
}

# So o security group do cluster EKS alcanca a porta 5432.
resource "aws_security_group" "rds" {
  name_prefix = "${var.name}-rds-"
  description = "PostgreSQL: acesso apenas do security group do cluster EKS"
  vpc_id      = var.vpc_id

  ingress {
    description     = "PostgreSQL vindo do cluster EKS"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [var.cluster_security_group_id]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_db_instance" "this" {
  for_each = local.bancos

  identifier     = "${var.name}-${each.key}-db"
  engine         = "postgres"
  engine_version = "16"
  instance_class = "db.t3.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = each.value
  username = local.usuario
  password = random_password.db[each.key].result

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  publicly_accessible    = false

  skip_final_snapshot     = true
  backup_retention_period = 0
  apply_immediately       = true
}
