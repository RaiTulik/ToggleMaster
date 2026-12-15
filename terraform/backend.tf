# Backend S3 parcial: bucket e region vem de backend.hcl (veja backend.hcl.example):
#   terraform init -backend-config=backend.hcl
# use_lockfile grava um arquivo .tflock no proprio bucket (nao precisa de DynamoDB).
terraform {
  backend "s3" {
    key          = "togglemaster/fase3/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
