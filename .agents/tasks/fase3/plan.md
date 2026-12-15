# Plano de Implementação – Fase 3 (ToggleMaster)

Idioma: tudo em português (pt-BR). Branch de trabalho: `Fase_ToggleMaster`, no próprio checkout. **Nunca** executar `git commit`, `git push` ou alterar remotes. Não rodar `terraform apply/destroy` nem criar nada na AWS.

## Decisões que fecham os pontos em aberto

### D1. Segredos: opção A (Terraform + `random_password` + provider `kubernetes`)
- `random_password` gera as senhas dos 3 RDS (`special = false`, para não quebrar a `DATABASE_URL`) e a `MASTER_KEY` do auth (48 caracteres). O Terraform monta as URLs e cria os Secrets `auth-secrets`, `flag-secrets`, `targeting-secrets` e `evaluation-secrets` (só `REDIS_URL`) no namespace `togglemaster`.
- Por que A: funciona no Academy sem IAM. B é manual, fora do Terraform. C (Sealed Secrets) precisa de controller, de `kubeseal` e de guardar a chave do controller. D (External Secrets + Secrets Manager) precisa de IRSA/IAM, que o Academy bloqueia.
- Risco aceito: o tfstate contém as senhas. Mitigação: bucket S3 com versionamento, criptografia SSE-S3, bloqueio de acesso público e `encrypt = true` no backend. Nada de segredo vai para o Git. `*.tfvars` fica no `.gitignore`.
- O ArgoCD nunca vê Secrets: `gitops/` não contém nenhum `Secret`, então `prune` não os remove.

### D2. `SERVICE_API_KEY` do evaluation: Job PostSync do ArgoCD no auth
- A chave só existe depois que o auth está no ar. Ela é gerada por `POST /admin/keys` com `Authorization: Bearer <MASTER_KEY>` (`auth-service/handlers.go`, `createKeyHandler`; resposta `{name,key,message}`). `local/init-service-key.py` é o modelo.
- Solução: `gitops/auth/bootstrap-service-key.yaml` com ServiceAccount + Role/RoleBinding (RBAC do K8s, não é IAM) + ConfigMap com um script Python (só stdlib) + `Job` com as anotações `argocd.argoproj.io/hook: PostSync` e `hook-delete-policy: BeforeHookCreation`. O Job lê `MASTER_KEY` do Secret `auth-secrets` (`secretKeyRef`), espera o auth, valida a chave existente (idempotente, como no script local) ou cria uma nova, e grava o Secret **`evaluation-api-key`** (chave `SERVICE_API_KEY`) pela API do Kubernetes usando o token da ServiceAccount.
- O Secret é separado de `evaluation-secrets` de propósito: o Terraform é dono de `evaluation-secrets` (`REDIS_URL`) e o Job é dono de `evaluation-api-key`, sem conflito de state. O `deployment.yaml` do evaluation lê `REDIS_URL` de um e `SERVICE_API_KEY` do outro.
- Enquanto o Secret não existe, o pod do evaluation fica em `CreateContainerConfigError` e o kubelet tenta de novo sozinho. Isso se resolve depois do primeiro sync do auth.
- Nenhuma alteração no código dos serviços. Documentar o comando manual de reexecução: `argocd app sync auth-service` (ou sync pela UI).

### D3. Subnets dos nós EKS: **públicas**
- Nós em subnet privada precisam de NAT Gateway (~US$ 0,045/h + dados, ~US$ 33/mês) ou de VPC endpoints de interface (também pagos) para puxar imagens do ECR e do Docker Hub. Isso gasta o crédito do Academy, então os nós ficam em subnets públicas (`map_public_ip_on_launch = true`).
- Compensação de segurança: RDS e ElastiCache ficam em subnets **privadas** (sem rota para a internet, sem NAT, não precisam de saída), `publicly_accessible = false`, e o security group deles só aceita a porta (5432/6379) vindo do security group do cluster EKS. Os nós não aceitam entrada da internet além do que o Service LoadBalancer do ingress-nginx abrir.
- O módulo `vpc` terá a variável `enable_nat_gateway` (padrão `false`) e exporta `public_subnet_ids` e `private_subnet_ids`. Documentar como migrar os nós para subnets privadas depois (ligar o NAT e trocar as subnets do node group).

### D4. Outras decisões
- `ArgoCD`: `helm_release` (chart `argo/argo-cd`, versão fixada, `Service` ClusterIP; acesso por `kubectl port-forward`, sem LoadBalancer extra). Providers: `hashicorp/helm ~> 2.17` (sintaxe de bloco `kubernetes {}`), `hashicorp/kubernetes`, `gavinbunney/kubectl` (para aplicar as `Application` sem exigir CRD no `plan`; `kubernetes_manifest` falharia no primeiro plan).
- NGINX Ingress e metrics-server entram no Terraform por `helm_release` (o ingress usa `ingressClassName: nginx`; os HPAs de evaluation e analytics precisam do metrics-server).
- Autenticação dos providers: `exec` com `aws eks get-token`. O cluster usa `authentication_mode = "API_AND_CONFIG_MAP"` e `bootstrap_cluster_creator_admin_permissions = true`, então a identidade que roda o `apply` vira admin.
- Namespace `togglemaster`: criado pelo Terraform (os Secrets precisam dele antes do primeiro sync). **Não** vai em `gitops/` (evita dono duplo). Desvio consciente do texto "namespace no gitops"; documentar.
- URL da SQS: o Terraform cria o ConfigMap `togglemaster-infra` (`AWS_SQS_URL`). Os deployments de evaluation e analytics leem `AWS_SQS_URL` dele. O `gitops/shared/configmap.yaml` perde esse campo e fica sem ID de conta.
- Imagem: o `deployment.yaml` guarda a URI completa. O CI reescreve a linha `image:` inteira usando o `registry` retornado pelo `amazon-ecr-login`, então o ID de conta nunca fica fixo no Git. O valor inicial é um placeholder claro `ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/togglemaster/<svc>:v1.0.0-inicial`.
- Bancos: cada RDS tem seu banco (`auth_db`, `flags_db`, `targeting_db`) e usa o usuário mestre (3 instâncias separadas, sem usuários restritos de `scripts/`). Tabelas: Jobs `postgres:16-alpine` no cluster (o RDS é privado e o laptop não o alcança), executados pelo Terraform com `wait_for_completion`, usando `file()` sobre `*/db/init.sql` (todos idempotentes: `IF NOT EXISTS`/`DROP TRIGGER IF EXISTS`). `sslmode=require` na `DATABASE_URL`.
- Credenciais AWS dos pods (SQS/DynamoDB): vêm da `LabRole` pelo perfil de instância dos nós. O node group usa launch template com `http_put_response_hop_limit = 2`, para os pods alcançarem o IMDSv2.
- `kubernetes/` (Fase 2) permanece intacto como legado; a fonte de verdade passa a ser `gitops/`. Não apagar nada.
- Repositório GitOps: mesma repo, pasta `gitops/`. Variável Terraform `gitops_repo_url` (obrigatória, sem default) substitui o placeholder `https://github.com/SEU_USUARIO/SEU_REPOSITORIO.git` nos YAML de `argocd/`. Variáveis sensíveis opcionais `gitops_repo_username`/`gitops_repo_token` criam o Secret de repositório do ArgoCD se o repo for privado (passar por `TF_VAR_...`, nunca em arquivo).
- Tag: `v1.0.0-<sha7>` (`${GITHUB_SHA::7}`).
- SAST: gosec e bandit não têm nível "CRÍTICO". O maior nível é HIGH. O pipeline falha em HIGH (`gosec -severity high`, `bandit -lll`) e o README explica a equivalência. O Trivy (fs e imagem) falha em CRITICAL com `--ignore-unfixed` (CVE sem correção publicada não deve travar o pipeline).
- Dependência conhecida: `golang.org/x/crypto v0.20.0` (auth-service) tem CVE-2024-45337, classificada como crítica. Atualizar para a versão mínima corrigida (>= v0.31.0, exige Go 1.20, compatível com `go 1.21`) com `go get` + `go mod tidy`. Demais bumps só se o Trivy local ou o CI acusarem CRITICAL.
- Versão do Go: confirmar se `golang:1.26-bookworm` existe (consulta ao Docker Hub). Se existir, o CI usa `go-version: "1.26"` (igual ao Dockerfile) e `go.mod` não muda. Se não existir, usar a maior tag existente nos 2 Dockerfiles Go e no CI.

## Ambiente de verificação (já verificado nesta exploração)
Nesta máquina **não há** `terraform`, `go`, `python` (só stub da Microsoft Store), `docker`, `aws` nem `helm`. Há `git`, `kubectl`, `winget`. O coder deve tentar instalar o necessário no escopo do usuário (`winget install --scope user Hashicorp.Terraform GoLang.Go Python.Python.3.12`) ou baixar os binários para uma pasta temporária fora do repo, então rodar as verificações. Se não conseguir instalar, registrar claramente em `findings` que o item **não foi verificado localmente** e quais comandos o CI ou o usuário devem rodar. Nunca declarar "passou" sem ter rodado.

## Ordem dos itens (dependência)

- [ ] 1. **GitOps: copiar e ajustar os manifestos** de `kubernetes/` para `gitops/<svc>/` (`deployment.yaml`, `service.yaml`, `hpa.yaml` onde existe), `gitops/shared/configmap.yaml`, `gitops/ingress.yaml`.
      Ajustes: imagem com placeholder (item D4); `SERVICE_API_KEY` do evaluation de `evaluation-api-key`; `AWS_SQS_URL` de evaluation e analytics de `togglemaster-infra`; remover `AWS_SQS_URL` do ConfigMap; sem `namespace.yaml`, sem Secrets.
      Files: `gitops/{auth,flag,targeting,evaluation,analytics}/*.yaml`, `gitops/shared/configmap.yaml`, `gitops/ingress.yaml`.
      Verify: validar YAML (`python -c "import yaml,glob;[list(yaml.safe_load_all(open(f,encoding='utf-8'))) for f in glob.glob('gitops/**/*.yaml',recursive=True)]"`; se existir, `kubectl apply --dry-run=client --validate=false -f gitops/<svc>` não precisa de cluster). Nenhum `453289458005` restante (confira lendo os arquivos, não como verificação de aprovação).

- [ ] 2. **Job PostSync da chave do evaluation** (D2) em `gitops/auth/bootstrap-service-key.yaml`. Depende do item 1 (nomes dos Secrets).
      Script Python stdlib adaptado de `local/init-service-key.py` (espera `/health`, valida chave existente em `/validate`, senão `POST /admin/keys` com `{"name":"evaluation-service"}`, grava/atualiza o Secret via `https://kubernetes.default.svc/api/v1/namespaces/togglemaster/secrets` com o token e CA da ServiceAccount). `securityContext` não root (10001), limites de recursos, `backoffLimit`, `ttlSecondsAfterFinished` ausente (o hook-delete-policy cuida).
      Files: `gitops/auth/bootstrap-service-key.yaml`.
      Verify: YAML válido; rodar o script com `python -m py_compile` (extraindo o texto do ConfigMap) e um teste rápido com `http.server` falso do auth + API K8s falsa, se viável. Se não for viável, registrar.

- [ ] 3. **ArgoCD Applications** em `argocd/application-{auth,flag,targeting,evaluation,analytics}.yaml` + `argocd/application-shared.yaml` (configmap + ingress; 6ª Application justificada pelo conteúdo compartilhado).
      `project: default`, `source.repoURL` com o placeholder, `targetRevision: main`, `path: gitops/<svc>`, `destination.server: https://kubernetes.default.svc`, `namespace: togglemaster`, `syncPolicy.automated: {prune: true, selfHeal: true}`, `syncOptions: [CreateNamespace=false]`.
      Files: `argocd/*.yaml`, `argocd/README.md` curto (pt-BR) explicando o placeholder.
      Verify: YAML válido (mesmo comando do item 1).

- [ ] 4. **Terraform base**: `terraform/` com `versions.tf` (`required_version = ">= 1.10"`, providers aws, random, kubernetes, helm ~> 2.17, kubectl), `backend.tf` (`backend "s3" { key, encrypt = true, use_lockfile = true }`; bucket e região via `-backend-config=backend.hcl`), `backend.hcl.example`, `providers.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars.example`, `.gitignore` (`*.tfstate`, `*.tfstate.*`, `.terraform/`, `*.tfvars`, `!*.tfvars.example`, `backend.hcl`, `crash.log`), `scripts/criar-bucket-tfstate.ps1` e `.sh` (create-bucket, versionamento, SSE AES256, public-access-block; `us-east-1` não aceita `LocationConstraint`).
      Files: `terraform/*.tf`, `terraform/*.example`, `terraform/.gitignore`, `terraform/scripts/*`.
      Verify: `terraform fmt -check -recursive` (após itens 5 a 7 existirem; aqui valida só o que existe).

- [ ] 5. **Módulos de infraestrutura** (dependem do item 4 para variáveis): `modules/vpc` (VPC, 2 AZ, 2 públicas + 2 privadas, IGW, route tables; NAT opcional desligado), `modules/eks` (`data "aws_iam_role" "lab"` com `var.lab_role_name`; cluster; node group `t3.medium`, desired 2, min 1, max 3, subnets públicas, launch template hop limit 2; **sem** recursos IAM nem OIDC provider), `modules/rds` (`for_each` auth/flag/targeting, postgres 16, `db.t3.micro`, 20 GB, subnet group privado, SG a partir do SG do cluster, `skip_final_snapshot = true`, `backup_retention_period = 0`, `random_password`), `modules/elasticache` (Redis 7, `cache.t3.micro`, 1 nó, privado), `modules/dynamodb` (`ToggleMasterAnalytics`, `PAY_PER_REQUEST`, hash key conforme `local/init-dynamodb.py`), `modules/sqs` (`togglemaster-events` + DLQ `togglemaster-events-dlq`, `maxReceiveCount = 5`, demais parâmetros conforme `local/elasticmq.conf`), `modules/ecr` (5 repos `togglemaster/<svc>`, `scan_on_push = true`, `force_delete = true`, `MUTABLE`).
      Files: `terraform/modules/{vpc,eks,rds,elasticache,dynamodb,sqs,ecr}/{main,variables,outputs}.tf`, `terraform/main.tf`.
      Verify: `terraform -chdir=terraform init -backend=false` e `terraform -chdir=terraform validate`.

- [ ] 6. **Módulo `k8s-bootstrap`** (D1, D4): namespace, os 4 Secrets, ConfigMap `togglemaster-infra`, 3 Jobs `db-init-<svc>` com `wait_for_completion`. Depende do item 5 (endpoints, senhas). Módulo `addons`: `helm_release` ingress-nginx, metrics-server, argo-cd (versões fixadas, buscar a versão atual do chart no momento), `kubectl_manifest` para cada `argocd/*.yaml` com `replace()` do placeholder pela `var.gitops_repo_url` e Secret de repositório opcional. `depends_on` garante: nós prontos antes dos Jobs; ArgoCD instalado antes das Applications.
      Files: `terraform/modules/k8s-bootstrap/*`, `terraform/modules/addons/*`, `terraform/main.tf`, `terraform/outputs.tf` (endpoints, URL SQS, URLs ECR, comando `aws eks update-kubeconfig`, **sem** outputs de senha, ou `sensitive = true`).
      Verify: `terraform -chdir=terraform fmt -check -recursive`, `init -backend=false`, `validate`.

- [ ] 7. **Testes mínimos dos 3 serviços** (sem mexer no comportamento).
      `auth-service/auth_test.go` (pacote `main`): `generateAPIKey` (não vazio, duas chamadas diferentes), `hashAPIKey` (64 hex, determinístico), `bearerKey`, `healthHandler` (200 em GET, 405 em POST), `validateKeyHandler` sem Bearer = 401 (retorna antes do banco), `masterKeyAuthMiddleware` rejeitando chave errada (ler `handlers.go` linhas 194+ antes). Sem banco real, sem sqlmock.
      `flag-service/test_app.py` e `targeting-service/test_app.py` no padrão unittest de `analytics-service/test_app.py`: definir `DATABASE_URL` e `AUTH_SERVICE_URL` fictícios no `os.environ` **antes** de `import app` (o módulo dá `sys.exit(1)` sem eles); `app.test_client()`: `/health` 200, rota protegida sem `Authorization` = 401, com `requests.get` mockado em 401 = 401, `POST` com corpo sem `name`/campos obrigatórios = 400 (ler as rotas de `targeting-service/app.py` para escolher casos que não tocam no banco).
      Files: `auth-service/auth_test.go`, `flag-service/test_app.py`, `targeting-service/test_app.py`.
      Verify: `go test ./...` em `auth-service`; `python -m pytest -q` em `flag-service` e `targeting-service` (após `pip install -r requirements.txt pytest`).

- [ ] 8. **Correções que afetam o pipeline**: confirmar `golang:1.26-bookworm` (D4); atualizar `golang.org/x/crypto` em `auth-service/go.mod`/`go.sum`; se `trivy` puder ser instalado (`winget install AquaSecurity.Trivy`), rodar `trivy fs --severity CRITICAL --ignore-unfixed` em cada serviço e corrigir só o que for CRITICAL.
      Files: `auth-service/go.mod`, `auth-service/go.sum` (e outros `go.mod`/`requirements.txt` só se houver CRITICAL).
      Verify: `go build ./... && go vet ./... && go test ./...` em `auth-service` e `evaluation-service`; `pytest` em `analytics-service`.

- [ ] 9. **Configs de lint**: `auth-service/.golangci.yml` e `evaluation-service/.golangci.yml` (linters padrão + `gosec` fora, pois o SAST roda em job próprio; `run.timeout`); `.flake8` em `flag-service`, `targeting-service`, `analytics-service` (`max-line-length` ajustado para o código existente passar sem refatoração, excluir `__pycache__`); `.bandit` opcional não necessário (usar `-r . -lll --exclude ./test_app.py`).
      Verify: `flake8` nos 3 serviços Python e `golangci-lint run` nos 2 Go (se instalável: `winget install GolangCI.golangci-lint`); corrigir apenas achados reais mínimos ou ajustar config documentando o motivo.

- [ ] 10. **5 workflows** `.github/workflows/ci-<svc>.yml` (padrão único, mudando só serviço/linguagem). Depende dos itens 1, 7, 8, 9.
      Gatilhos: `pull_request` e `push` em `main`, com `paths: ['<svc>/**', '.github/workflows/ci-<svc>.yml']`. `permissions: contents: read` no topo.
      Jobs: `build-test` (Go: `setup-go` + `go build ./...` + `go vet ./...` + `go test ./...`; Python: `setup-python 3.12` + `pip install -r requirements.txt pytest` + `pytest`), `lint` (golangci-lint-action / flake8), `security` (Trivy fs `--severity CRITICAL --exit-code 1 --ignore-unfixed` + gosec `-severity high` ou `bandit -r . -lll`), `docker` (`needs: [build-test, lint, security]`; build com Buildx; Trivy da imagem CRITICAL antes do push; no `push` em `main`: `configure-aws-credentials` com os Secrets do Academy, `amazon-ecr-login`, push da tag `v1.0.0-${GITHUB_SHA::7}`; em PR só build e scan, sem credenciais), `update-gitops` (só `push` em `main`, `needs: docker`, `permissions: contents: write`, `concurrency: group: gitops-update` sem cancelar; `sed -i -E` troca a linha `image:` do `gitops/<svc>/deployment.yaml` pela URI completa; `git pull --rebase` + commit `chore(gitops): <svc> v1.0.0-<sha7> [skip ci]` com usuário `github-actions[bot]` + `git push` com retry de até 5 tentativas; sem mudança = sai sem erro).
      Versões das actions: pinar versão atual verificada no momento (buscar na web); preferir SHA completo para Trivy e demais de terceiros.
      Files: `.github/workflows/ci-{auth,flag,targeting,evaluation,analytics}.yml`.
      Verify: YAML válido (`python -c yaml.safe_load`); se `actionlint` instalável, rodar `actionlint`. Validar localmente o comando `sed` com um `deployment.yaml` de teste.

- [ ] 11. **Documentação em pt-BR**: `docs/fase3/README.md` (passo a passo iniciante: instalar ferramentas, credenciais do Academy e expiração, criar bucket, `terraform init -backend-config=backend.hcl`/`plan`/`apply`, kubeconfig, o que o Terraform já faz (tabelas, Secrets), GitHub Secrets/Variables e como obter cada um (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`, `AWS_REGION`; Settings > Actions > General > Workflow permissions "Read and write"), primeira execução do CI e o placeholder da imagem, ArgoCD (senha inicial, port-forward), validar fluxo `/evaluate`, validar falha em CRITICAL, destroy (apagar Ingress/LoadBalancer antes), custos, riscos, lista de ajustes feitos, decisões D1 a D4). `docs/fase3/seguranca-sast.md` (didático: o que são SCA e SAST, como gosec, bandit e Trivy funcionam, como rodar localmente no Windows e como ler resultados). `docs/fase3/testes.md` (como rodar os testes dos 5 serviços). Atualizar `README.md`: remover/substituir os trechos de `kubectl apply`/`kubectl create secret` e a frase de que IaC/GitOps não existem, apontando para `docs/fase3/README.md`. Atualizar `.gitignore` da raiz se necessário.
      Verify: reler os comandos citados contra os arquivos reais (nomes de Secrets, variáveis, caminhos); `git status` mostra apenas arquivos novos/alterados e `git log -1` continua em `a2aa954`.

## Ordem das funcionalidades (FEAT)
FEAT-001 GitOps+ArgoCD (itens 1 a 3) → FEAT-002 Terraform (4 a 6) → FEAT-003 Testes, correções, lint e workflows (7 a 10) → FEAT-004 Documentação (11). FEAT-003 e FEAT-002 são independentes entre si; a ordem acima só prioriza o que o Terraform lê (`argocd/*.yaml`).

## Digest

Verificado nesta exploração: branch `Fase_ToggleMaster`; `git status` só tem `.agents/` não rastreado; HEAD `a2aa954`. Não existem `terraform/`, `.github/`, `gitops/`, `argocd/`. Não há `terraform`, `go`, `python`, `docker`, `aws`, `helm` instalados. Testes existentes que passavam no repo: não executados (sem Go/Python). Comandos de build/teste do projeto: Go `go build ./... && go vet ./... && go test ./...`; Python `python -m pytest -q` (analytics: `test_app.py`, unittest).

| Arquivo | Bloco a alterar | Teste/verificação | O que foi lido |
|---|---|---|---|
| `kubernetes/*/deployment.yaml` (origem) | `image:` (`453289458005...:fase2`), `secretKeyRef` | YAML válido | evaluation/auth/analytics lidos; flag/targeting seguem o mesmo molde (confirmar ao copiar) |
| `kubernetes/shared/configmap.yaml` | linha `AWS_SQS_URL` com ID de conta | YAML válido | lido |
| `kubernetes/ingress.yaml` | só `/evaluate`, `ingressClassName: nginx` | YAML válido | lido |
| `kubernetes/namespace.yaml` | não copiar (Terraform cria) | n/a | lido |
| `auth-service/handlers.go` | `createKeyHandler` (l.127), `masterKeyAuthMiddleware` (l.194), `validateKeyHandler` (l.82), `healthHandler` (l.56), `bearerKey` (l.35) | `auth-service/auth_test.go` novo | linhas 1 a 130 lidas; 130+ falta ler |
| `auth-service/key.go` | `generateAPIKey`, `hashAPIKey` | `auth_test.go` | só assinaturas |
| `auth-service/go.mod` | `golang.org/x/crypto v0.20.0` | `go build/test` | lido |
| `auth-service/Dockerfile`, `evaluation-service/Dockerfile` | `FROM golang:1.26-bookworm` | confirmar tag | lido (auth); evaluation não lido |
| `flag-service/app.py` | `sys.exit(1)` no import sem `DATABASE_URL`/`AUTH_SERVICE_URL`; `require_auth`; `/health`; `POST /flags` | `flag-service/test_app.py` novo | linhas 1 a 250 lidas |
| `targeting-service/app.py` | mesmo molde; rotas não lidas após l.80 | `targeting-service/test_app.py` novo | linhas 1 a 80 lidas |
| `analytics-service/test_app.py` | molde de teste (env antes do `import app`, unittest) | `pytest` | lido (30 primeiras linhas) |
| `local/init-service-key.py` | lógica do Job de chave | script do item 2 | lido |
| `*/db/init.sql` (3) | usados por `file()` no Terraform | Jobs db-init | lidos, idempotentes |
| `local/init-dynamodb.py`, `local/elasticmq.conf` | chave e parâmetros da tabela/fila | `terraform validate` | **não lidos**; ler no item 5 |
| `.gitignore` (raiz) | já ignora `.env*`, Python | n/a | lido |
| `README.md` | trechos de `kubectl apply`/`create secret` e "limites" | revisão manual | só cabeçalhos lidos |
