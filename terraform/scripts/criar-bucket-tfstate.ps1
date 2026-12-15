# Cria o bucket S3 do estado do Terraform (versionado, criptografado e privado).
# Uso: .\criar-bucket-tfstate.ps1 -Bucket togglemaster-tfstate-meunome123 [-Region us-east-1]
param(
    [Parameter(Mandatory = $true)][string]$Bucket,
    [string]$Region = "us-east-1"
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command aws -ErrorAction SilentlyContinue)) {
    Write-Error "AWS CLI nao encontrado. Instale a AWS CLI e configure as credenciais do AWS Academy."
}

Write-Host "Criando o bucket '$Bucket' na regiao $Region..."
if ($Region -eq "us-east-1") {
    # us-east-1 nao aceita LocationConstraint.
    aws s3api create-bucket --bucket $Bucket --region $Region
}
else {
    aws s3api create-bucket --bucket $Bucket --region $Region --create-bucket-configuration "LocationConstraint=$Region"
}
if ($LASTEXITCODE -ne 0) { throw "Falha ao criar o bucket." }

Write-Host "Ativando versionamento..."
aws s3api put-bucket-versioning --bucket $Bucket --versioning-configuration Status=Enabled
if ($LASTEXITCODE -ne 0) { throw "Falha ao ativar o versionamento." }

Write-Host "Ativando criptografia AES256..."
# O JSON vai por arquivo temporario para evitar problemas de aspas no PowerShell.
$arquivoCripto = [System.IO.Path]::GetTempFileName()
try {
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}' | Set-Content -Path $arquivoCripto -Encoding ascii
    $uriCripto = "file://" + ($arquivoCripto -replace '\\', '/')
    aws s3api put-bucket-encryption --bucket $Bucket --server-side-encryption-configuration $uriCripto
    if ($LASTEXITCODE -ne 0) { throw "Falha ao ativar a criptografia." }
}
finally {
    Remove-Item -Path $arquivoCripto -ErrorAction SilentlyContinue
}

Write-Host "Bloqueando acesso publico..."
aws s3api put-public-access-block --bucket $Bucket --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
if ($LASTEXITCODE -ne 0) { throw "Falha ao bloquear o acesso publico." }

Write-Host "Pronto. Use este bucket em terraform/backend.hcl (veja backend.hcl.example)."
