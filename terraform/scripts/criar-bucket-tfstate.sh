#!/usr/bin/env bash
# Cria o bucket S3 do estado do Terraform (versionado, criptografado e privado).
# Uso: ./criar-bucket-tfstate.sh togglemaster-tfstate-meunome123 [us-east-1]
set -euo pipefail

BUCKET="${1:-}"
REGION="${2:-us-east-1}"

if [ -z "$BUCKET" ]; then
  echo "Uso: $0 <nome-do-bucket> [regiao]" >&2
  exit 1
fi

if ! command -v aws >/dev/null 2>&1; then
  echo "AWS CLI nao encontrado. Instale a AWS CLI e configure as credenciais do AWS Academy." >&2
  exit 1
fi

echo "Criando o bucket '$BUCKET' na regiao $REGION..."
if [ "$REGION" = "us-east-1" ]; then
  # us-east-1 nao aceita LocationConstraint.
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION"
else
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" \
    --create-bucket-configuration "LocationConstraint=$REGION"
fi

echo "Ativando versionamento..."
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled

echo "Ativando criptografia AES256..."
aws s3api put-bucket-encryption --bucket "$BUCKET" \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

echo "Bloqueando acesso publico..."
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

echo "Pronto. Use este bucket em terraform/backend.hcl (veja backend.hcl.example)."
