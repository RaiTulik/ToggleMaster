# No AWS Academy nao se cria IAM: cluster e nos usam a LabRole existente.
data "aws_iam_role" "lab" {
  name = var.lab_role_name
}

resource "aws_eks_cluster" "this" {
  name     = var.cluster_name
  role_arn = data.aws_iam_role.lab.arn
  version  = var.kubernetes_version

  vpc_config {
    subnet_ids              = concat(var.public_subnet_ids, var.private_subnet_ids)
    endpoint_public_access  = true
    endpoint_private_access = false
  }

  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = true
  }
}

# Launch template: IMDSv2 com hop limit 2 para os pods alcancarem as credenciais da LabRole.
resource "aws_launch_template" "nos" {
  name_prefix = "${var.cluster_name}-nos-"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  tag_specifications {
    resource_type = "instance"

    tags = { Name = "${var.cluster_name}-no" }
  }
}

# Nos em subnets PUBLICAS (sem NAT, para nao gastar credito do Academy).
resource "aws_eks_node_group" "this" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = "${var.cluster_name}-nos"
  node_role_arn   = data.aws_iam_role.lab.arn
  subnet_ids      = var.public_subnet_ids
  instance_types  = [var.node_instance_type]

  scaling_config {
    desired_size = var.node_desired_size
    min_size     = var.node_min_size
    max_size     = var.node_max_size
  }

  launch_template {
    id      = aws_launch_template.nos.id
    version = aws_launch_template.nos.latest_version
  }
}
