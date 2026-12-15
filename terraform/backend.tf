# Backend S3 parcial: bucket e region vem de backend.hcl (veja backend.hcl.example):
#   terraform init -backend-config=backend.hcl
# use_lockfile grava um arquivo .tflock no proprio bucket (nao precisa de DynamoDB).
terraform {
  backend "s3" {
    bucket      = "fiap-aic-terraform-state"
    key          = "togglemaster/fase3/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
    profile = "lab"
  }
}
