# Log de integração – Fase 3 (iteração 1)

Sem commit, sem push, sem `terraform apply/destroy`, sem recursos AWS.

## Ferramentas
- Terraform 1.17.3: o `winget` falhou (erro de certificado). Baixei o binário do releases.hashicorp.com para `%TEMP%\tf`, fora do repositório.
- Go 1.27.5, Python 3.12.10 e kubectl já estavam instalados. `docker`, `aws`, `helm`, `yamllint`, `actionlint`, `golangci-lint` e `trivy` não foram instalados.

## Verificações executadas
| Verificação | Resultado |
|---|---|
| `terraform fmt -check -recursive` | OK (código 0) |
| `terraform init -backend=false` | OK |
| `terraform validate` | OK ("configuration is valid") |
| `go build`, `go vet`, `go test` em auth-service e evaluation-service (com `GOFLAGS=-mod=readonly`) | OK |
| `pytest` em flag-service (4), targeting-service (5) e analytics-service (4) | OK |
| `flake8 .` nos 3 serviços Python | OK, sem achados |
| `bandit -r . -lll --exclude ./test_app.py` nos 3 serviços Python | OK, sem achados |
| Parse YAML (`yaml.safe_load_all`) de `gitops/`, `argocd/` e `.github/workflows/` | OK (26 arquivos) |
| `kubectl apply --dry-run=client --validate=false` em `gitops/` (exceto o Job PostSync) | OK |

## Coerência entre FEATs (conferida lendo os arquivos)
- Secrets criados pelo Terraform (`auth-secrets`, `flag-secrets`, `targeting-secrets`, `evaluation-secrets`) batem com os `secretKeyRef` dos 5 `deployment.yaml`.
- `evaluation-api-key` (chave `SERVICE_API_KEY`): criado pelo Job PostSync, lido pelo evaluation. O Terraform não o cria, então não há dono duplo.
- ConfigMap `togglemaster-infra` (`AWS_SQS_URL`): criado pelo módulo `k8s-bootstrap`, lido por evaluation e analytics. `gitops/shared/configmap.yaml` (`togglemaster-config`) não tem mais `AWS_SQS_URL`.
- Os workflows usam `gitops/<svc>/deployment.yaml` com `GITOPS_DIR` = auth, flag, targeting, evaluation, analytics. Todos esses arquivos existem. As 6 Applications apontam para `gitops/<svc>` e `gitops/shared`, que também existem.
- O módulo `addons` lê `argocd/application-*.yaml`. O placeholder do `repoURL` é igual ao do módulo e `targetRevision: main` é trocado por `var.gitops_revision`.
- O módulo `k8s-bootstrap` lê `<svc>-service/db/init.sql`. Os 3 arquivos existem.
- Variáveis citadas em `docs/fase3/README.md` (`gitops_repo_url`, `kubernetes_version`, `TF_VAR_gitops_repo_username/token`, `backend.hcl`, `terraform.tfvars`) existem em `variables.tf` e nos `*.example`. A doc cita o caminho `gitops/shared/ingress.yaml`, que existe.
- Nenhuma ocorrência de `453289458005` em `gitops/`. A imagem usa o placeholder `ACCOUNT_ID...:v1.0.0-inicial`.

## Correções feitas
- Nenhuma costura precisou de correção.
- Limpeza de artefatos que eu mesmo gerei: `go build` com `GOFLAGS=-mod=mod` (definido nesta máquina) reescreveu `evaluation-service/go.mod` e criou `.exe`. Restaurei o `go.mod` (`git checkout -- evaluation-service/go.mod`) e removi os `.exe`. Com `-mod=readonly` o build, o vet e o teste passam sem alterar o `go.mod`.

## Não verificado localmente
- `terraform plan/apply`, `aws`, ArgoCD, Job PostSync em cluster, CI no GitHub (sem credenciais AWS nem cluster).
- `actionlint`, `golangci-lint`, `gosec`, `trivy` e build de imagem Docker (ferramentas não instaladas aqui). O `gosec` e o Trivy só rodam no CI.
- `kubectl --dry-run` de `gitops/auth/bootstrap-service-key.yaml` (apenas parse YAML).
- Aviso: o `go.mod` do evaluation-service lista `miniredis` como `// indirect`, mas os testes o importam. Isso passa com `-mod=readonly`; não alterei por não ser pedido.
