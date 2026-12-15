module "vpc" {
  source = "./modules/vpc"

  name               = var.cluster_name
  vpc_cidr           = var.vpc_cidr
  enable_nat_gateway = var.enable_nat_gateway
}

module "eks" {
  source = "./modules/eks"

  cluster_name       = var.cluster_name
  kubernetes_version = var.kubernetes_version
  lab_role_name      = var.lab_role_name
  public_subnet_ids  = module.vpc.public_subnet_ids
  private_subnet_ids = module.vpc.private_subnet_ids
  node_instance_type = var.node_instance_type
  node_desired_size  = var.node_desired_size
  node_min_size      = var.node_min_size
  node_max_size      = var.node_max_size
}

module "rds" {
  source = "./modules/rds"

  name                      = var.cluster_name
  vpc_id                    = module.vpc.vpc_id
  private_subnet_ids        = module.vpc.private_subnet_ids
  cluster_security_group_id = module.eks.cluster_security_group_id
}

module "elasticache" {
  source = "./modules/elasticache"

  name                      = var.cluster_name
  vpc_id                    = module.vpc.vpc_id
  private_subnet_ids        = module.vpc.private_subnet_ids
  cluster_security_group_id = module.eks.cluster_security_group_id
}

module "dynamodb" {
  source = "./modules/dynamodb"
}

module "sqs" {
  source = "./modules/sqs"
}

module "ecr" {
  source = "./modules/ecr"
}

# Namespace, Secrets, ConfigMap e Jobs db-init. Esperam os nos prontos e os bancos disponiveis.
module "k8s_bootstrap" {
  source = "./modules/k8s-bootstrap"

  bancos         = module.rds.bancos
  redis_endpoint = module.elasticache.endpoint
  redis_port     = module.elasticache.port
  sqs_url        = module.sqs.queue_url

  depends_on = [module.eks, module.rds]
}

# ingress-nginx, metrics-server, ArgoCD e Applications. As Applications so entram
# depois dos Secrets, para o primeiro sync encontrar tudo pronto.
module "addons" {
  source = "./modules/addons"

  gitops_repo_url      = var.gitops_repo_url
  gitops_revision      = var.gitops_revision
  gitops_repo_username = var.gitops_repo_username
  gitops_repo_token    = var.gitops_repo_token

  depends_on = [module.k8s_bootstrap]
}
