# ToggleMaster — Fase 3 (IaC, CI/CD e GitOps)

Este guia leva uma pessoa iniciante do zero até o sistema rodando no AWS Academy com Terraform, GitHub Actions e ArgoCD. Todos os comandos usam PowerShell (Windows) e partem da raiz do repositório, salvo indicação contrária.

Documentos relacionados:

- [seguranca-sast.md](seguranca-sast.md): SCA, SAST (Trivy, gosec, bandit) e como tratar achados.
- [testes.md](testes.md): como rodar os testes dos cinco serviços.

## 1. Visão geral

```text
Você (git push em main)
   |
   v
GitHub Actions (.github/workflows/ci-<serviço>.yml)
   build/test -> lint -> segurança (Trivy, gosec/bandit) -> docker + Trivy da imagem
   -> push no ECR (togglemaster/<serviço>-service:v1.0.0-<sha7>)
   -> commit automático no gitops/<serviço>/deployment.yaml (linha image:)
   |
   v
ArgoCD (dentro do EKS) observa gitops/ e sincroniza com prune + selfHeal
   |
   v
Pods no namespace togglemaster
```

O Terraform (pasta `terraform/`) cria a infraestrutura: VPC, EKS, 3 RDS PostgreSQL, ElastiCache Redis, DynamoDB, SQS, 5 repositórios ECR, o namespace, os Secrets, as tabelas dos bancos, o NGINX Ingress, o Metrics Server e o ArgoCD com as 6 Applications.

## 2. O que você precisa preencher

| O que | Onde | Observação |
|---|---|---|
| `gitops_repo_url` | `terraform/terraform.tfvars` | URL do seu repositório no GitHub (obrigatória, sem valor padrão) |
| Nome do bucket do estado | `terraform/backend.hcl` | Nome único no mundo, por exemplo `togglemaster-tfstate-seunome123` |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | GitHub > Settings > Secrets and variables > Actions > **Secrets** | Mudam a cada sessão do Academy |
| `AWS_REGION` (`us-east-1`) | GitHub > Settings > Secrets and variables > Actions > **Variables** | |
| Workflow permissions "Read and write" | GitHub > Settings > Actions > General | Necessário para o CI gravar em `gitops/` |
| `gitops_repo_username` e `gitops_repo_token` | Variáveis de ambiente `TF_VAR_...` | Só se o repositório for privado |

Nenhum segredo real fica no Git. As senhas dos bancos e a `MASTER_KEY` são geradas pelo Terraform.

## 3. Ferramentas

Instale:

- Git.
- AWS CLI v2.
- Terraform 1.10 ou superior (o backend usa `use_lockfile`).
- kubectl.
- Helm (opcional; o Terraform instala os charts sozinho).
- ArgoCD CLI (opcional; a UI e o `kubectl` bastam).

Confira:

```powershell
git --version
aws --version
terraform version
kubectl version --client
```

## 4. Credenciais do AWS Academy

1. No Academy, abra o laboratório e clique em **Start Lab**. Espere a bolinha ficar verde.
2. Clique em **AWS Details** e depois em **Show** ao lado de "AWS CLI".
3. Copie os **três valores**: `aws_access_key_id`, `aws_secret_access_key` e `aws_session_token`.
4. Cole no arquivo `C:\Users\<seu usuário>\.aws\credentials`, no perfil `[default]`:

```ini
[default]
aws_access_key_id=...
aws_secret_access_key=...
aws_session_token=...
```

5. Teste:

```powershell
aws sts get-caller-identity
```

Essas credenciais **expiram** quando a sessão do laboratório acaba (cerca de 4 horas). Ao iniciar uma nova sessão, repita os passos 2 a 4 e atualize também os 3 Secrets do GitHub. Não grave esses valores em nenhum arquivo do repositório.

## 5. Criar o bucket do estado do Terraform

O estado do Terraform fica num bucket S3 versionado, criptografado e privado. Crie-o uma única vez:

```powershell
.\terraform\scripts\criar-bucket-tfstate.ps1 -Bucket togglemaster-tfstate-seunome123 -Region us-east-1
```

(No Linux/macOS: `bash terraform/scripts/criar-bucket-tfstate.sh togglemaster-tfstate-seunome123 us-east-1`.)

Depois crie os dois arquivos de configuração a partir dos exemplos:

```powershell
Copy-Item terraform\backend.hcl.example terraform\backend.hcl
Copy-Item terraform\terraform.tfvars.example terraform\terraform.tfvars
```

Edite `terraform\backend.hcl` e coloque o nome do seu bucket. Edite `terraform\terraform.tfvars` e troque `gitops_repo_url` pela URL do seu repositório (por exemplo `https://github.com/seuusuario/ToggleMaster.git`). Os dois arquivos estão no `.gitignore`.

Variáveis disponíveis (todas em `terraform/variables.tf`):

| Variável | Padrão | Uso |
|---|---|---|
| `region` | `us-east-1` | Região AWS |
| `cluster_name` | `togglemaster` | Nome do cluster EKS |
| `kubernetes_version` | `1.32` | Versão do EKS |
| `lab_role_name` | `LabRole` | Role do Academy usada por cluster e nós |
| `vpc_cidr` | `10.0.0.0/16` | CIDR da VPC |
| `enable_nat_gateway` | `false` | NAT Gateway (tem custo) |
| `node_instance_type` | `t3.medium` | Tipo dos nós |
| `node_desired_size` / `node_min_size` / `node_max_size` | 2 / 1 / 3 | Tamanho do node group |
| `gitops_repo_url` | sem padrão | **Obrigatória** |
| `gitops_revision` | `main` | Branch observada pelo ArgoCD |
| `gitops_repo_username` / `gitops_repo_token` | vazio | Repositório privado (sensível) |

Repositório privado: defina antes do `plan`:

```powershell
$env:TF_VAR_gitops_repo_username = "seu-usuario-github"
$env:TF_VAR_gitops_repo_token = "token-com-permissao-de-leitura"
```

## 6. Executar o Terraform

```powershell
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform plan
terraform -chdir=terraform apply
```

O `apply` pede confirmação (`yes`). O EKS leva cerca de 15 minutos; o total pode passar de 25 minutos com RDS, ArgoCD e os Jobs de banco.

Se o primeiro `apply` falhar:

- **Erro de provider Kubernetes/Helm sem host ou conexão recusada:** o cluster ainda não existia quando os providers foram configurados. Crie o cluster primeiro e rode de novo:

```powershell
terraform -chdir=terraform apply -target=module.eks
terraform -chdir=terraform apply
```

- **`ExpiredToken` ou `InvalidClientTokenId`:** as credenciais do Academy expiraram. Renove (seção 4) e rode `apply` de novo. O Terraform continua de onde parou.
- **Acesso negado (`AccessDenied`) em algum serviço:** a `LabRole` não permite aquele recurso. Anote a mensagem e consulte o professor.
- **Versão do Kubernetes não suportada:** troque `kubernetes_version` no `terraform.tfvars` por uma versão listada no console do EKS.

Quando terminar, veja as saídas:

```powershell
terraform -chdir=terraform output
```

Saídas: `cluster_name`, `update_kubeconfig_command`, `argocd_port_forward_command`, `rds_endpoints`, `redis_endpoint`, `sqs_url`, `dynamodb_table_name`, `ecr_repository_urls`. Nenhuma delas mostra senha.

Configure o `kubectl`:

```powershell
aws eks update-kubeconfig --region us-east-1 --name togglemaster
kubectl get nodes
```

### O que o Terraform já faz por você

- Cria o namespace `togglemaster`.
- Cria os Secrets `auth-secrets` (`DATABASE_URL`, `MASTER_KEY`), `flag-secrets` e `targeting-secrets` (`DATABASE_URL`, com `sslmode=require`) e `evaluation-secrets` (`REDIS_URL`).
- Cria o ConfigMap `togglemaster-infra` (`AWS_SQS_URL`).
- Cria as tabelas nos 3 bancos RDS por Jobs `db-init-auth`, `db-init-flag` e `db-init-targeting` (imagem `postgres:16-alpine`, que executam os `*/db/init.sql`). Também cria o Secret auxiliar `db-init-credentials`, usado só por esses Jobs.
- Instala o ingress-nginx, o metrics-server e o ArgoCD (Helm).
- Cria as 6 Applications do ArgoCD (`auth-service`, `flag-service`, `targeting-service`, `evaluation-service`, `analytics-service`, `togglemaster-shared`), apontando para o seu `gitops_repo_url`.

Confira:

```powershell
kubectl get secrets,configmaps -n togglemaster
kubectl get jobs -n togglemaster
kubectl get pods -n ingress-nginx
kubectl get applications -n argocd
```

## 7. GitHub: Secrets, Variables e permissões

No repositório do GitHub:

1. **Settings > Secrets and variables > Actions > Secrets > New repository secret.** Crie:
   - `AWS_ACCESS_KEY_ID`
   - `AWS_SECRET_ACCESS_KEY`
   - `AWS_SESSION_TOKEN`

   Os três valores vêm do **AWS Details** do Academy (seção 4). Atualize-os a cada nova sessão.
2. **Settings > Secrets and variables > Actions > Variables > New repository variable.** Crie `AWS_REGION` com o valor `us-east-1`.
3. **Settings > Actions > General > Workflow permissions:** marque **Read and write permissions** e salve. Sem isso o job `update-gitops` não consegue dar `git push` na pasta `gitops/`.

## 8. Primeira execução do CI e o placeholder de imagem

Os `deployment.yaml` de `gitops/` trazem uma imagem de partida com um placeholder:

```text
ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/togglemaster/<serviço>-service:v1.0.0-inicial
```

Essa imagem não existe no ECR, então os pods ficam em `ImagePullBackOff` até o primeiro CI. O CI substitui a linha `image:` inteira pelo endereço real (o ID da conta vem do `amazon-ecr-login`, por isso nunca fica fixo no Git).

Para disparar o CI, faça push para `main` de uma alteração dentro da pasta de cada serviço (ou do próprio workflow). Um push que inclua os arquivos dos cinco workflows já dispara os cinco. Cada workflow só roda quando o seu serviço (`<serviço>-service/**`) ou o próprio arquivo do workflow muda:

| Workflow | Serviço |
|---|---|
| `.github/workflows/ci-auth.yml` | `auth-service` |
| `.github/workflows/ci-flag.yml` | `flag-service` |
| `.github/workflows/ci-targeting.yml` | `targeting-service` |
| `.github/workflows/ci-evaluation.yml` | `evaluation-service` |
| `.github/workflows/ci-analytics.yml` | `analytics-service` |

Jobs de cada workflow: `build-test`, `lint`, `security`, `docker` e `update-gitops`. Em pull request só rodam os quatro primeiros e a imagem não é enviada ao ECR. No push em `main`, o `docker` envia a tag `v1.0.0-<sha7>` e o `update-gitops` grava um commit `chore(gitops): <serviço> v1.0.0-<sha7> [skip ci]` feito por `github-actions[bot]`.

Depois do CI, atualize seu clone antes de novas alterações: `git pull`.

## 9. ArgoCD

Obtenha a senha inicial do usuário `admin`:

```powershell
$b64 = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}"
[System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($b64))
```

Abra a interface (deixe o terminal aberto):

```powershell
kubectl -n argocd port-forward svc/argocd-server 8080:443
```

Acesse `https://localhost:8080` (aceite o aviso de certificado), usuário `admin`. As 6 Applications devem ficar `Synced` e `Healthy`.

A chave de serviço do evaluation é criada automaticamente. O Job `bootstrap-service-key` (hook PostSync em `gitops/auth/bootstrap-service-key.yaml`) roda depois do sync do auth, gera a chave pelo `POST /admin/keys` e grava o Secret `evaluation-api-key` (chave `SERVICE_API_KEY`). Enquanto esse Secret não existe, o pod do evaluation fica em `CreateContainerConfigError` e se resolve sozinho. Para reexecutar o Job:

```powershell
argocd app sync auth-service
```

Ou use o botão **Sync** da Application `auth-service` na UI. O Job é idempotente: valida a chave existente e só cria outra se ela estiver ausente ou inválida.

## 10. Validar o fluxo `/evaluate` pelo Ingress

```powershell
kubectl get pods -n togglemaster
kubectl get svc -n ingress-nginx
```

Copie o `EXTERNAL-IP` (hostname) do serviço `ingress-nginx-controller`. O Ingress só expõe `/evaluate`. Antes é preciso ter uma chave de API, uma flag e uma regra. Use um port-forward para o auth, flag e targeting (cada comando em um terminal):

```powershell
kubectl -n togglemaster port-forward svc/auth-service 8001:8001
kubectl -n togglemaster port-forward svc/flag-service 8002:8002
kubectl -n togglemaster port-forward svc/targeting-service 8003:8003
```

Leia a `MASTER_KEY` gerada pelo Terraform (ela não está no Git):

```powershell
$mk = kubectl -n togglemaster get secret auth-secrets -o jsonpath="{.data.MASTER_KEY}"
$master = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($mk))
```

Depois siga os mesmos passos de criar chave, flag e regra do README principal (seção "Teste do fluxo completo"), trocando `http://localhost:8001` pelo port-forward acima e `$master` no lugar de `local_master_123`. Por fim:

```powershell
$host_lb = "COLE_AQUI_O_HOSTNAME_DO_BALANCEADOR"
Invoke-RestMethod -Uri "http://$host_lb/evaluate?user_id=teste&flag_name=NOME_DA_FLAG"
```

A resposta esperada é HTTP 200 com `result` e `event_id`. Depois de alguns segundos, o evento aparece na tabela `ToggleMasterAnalytics` do DynamoDB.

## 11. Validar que o CI falha em CRITICAL (opcional)

Para ver o gate funcionando, abra um pull request que adicione uma dependência vulnerável com CVE crítica e com correção publicada (por exemplo, fixe uma versão antiga de uma biblioteca no `requirements.txt` de um serviço). O job `security` deve falhar no passo do Trivy. Feche o pull request sem fazer merge. Detalhes em [seguranca-sast.md](seguranca-sast.md).

## 12. Encerrar e destruir (terraform destroy)

O Ingress cria um Load Balancer na AWS que o Terraform não conhece. Se ele existir quando a VPC for apagada, o `destroy` trava. Apague antes:

```powershell
kubectl delete ingress --all -n togglemaster
kubectl delete svc ingress-nginx-controller -n ingress-nginx
kubectl -n argocd delete applications --all
```

Espere alguns minutos o balanceador sumir e então:

```powershell
terraform -chdir=terraform destroy
```

Os repositórios ECR usam `force_delete`, então são apagados mesmo com imagens. O bucket do estado não é gerenciado pelo Terraform: apague-o à mão no console do S3 (esvazie as versões) se quiser limpar tudo.

## 13. Custos

Tudo foi pensado para o crédito do Academy:

- EKS (plano de controle) e 2 nós `t3.medium`: o maior custo, cobrado por hora.
- 3 RDS `db.t3.micro` (20 GB cada) e 1 ElastiCache `cache.t3.micro`: cobrados por hora.
- 1 Load Balancer do ingress-nginx: cobrado por hora.
- DynamoDB (sob demanda), SQS e ECR: custo mínimo em uso de laboratório.
- NAT Gateway: **desligado** (`enable_nat_gateway = false`), pois custa cerca de US$ 0,045 por hora mais tráfego.

Destrua o ambiente ao fim de cada demonstração (seção 12) e acompanhe o saldo no Academy.

## 14. Riscos e limitações

- O `terraform.tfstate` contém as senhas dos bancos e a `MASTER_KEY` (geradas por `random_password`). Por isso o bucket é versionado, criptografado (AES256), bloqueia acesso público e o backend usa `encrypt = true`. Não compartilhe o bucket.
- Nós do EKS em subnets públicas (decisão D3). RDS e ElastiCache ficam em subnets privadas.
- Credenciais do Academy expiram. Se o CI falhar no login da AWS, atualize os 3 Secrets do GitHub.
- A `LabRole` dá acesso a SQS e DynamoDB aos pods pelo perfil de instância dos nós (IMDSv2 com `http_put_response_hop_limit = 2`). É um expediente do Academy, não uma prática para produção.
- Não foi possível rodar `terraform plan/apply`, `docker build`, push no ECR nem o ArgoCD real durante o desenvolvimento (sem credenciais AWS). Esses passos acontecem na sua máquina e no GitHub Actions. Se algum falhar, registre a mensagem de erro.
- Falsos positivos do gosec no evaluation-service estão documentados em [seguranca-sast.md](seguranca-sast.md).

## 15. Ajustes feitos para a Fase 3

- **Terraform** em `terraform/` com módulos `vpc`, `eks`, `rds`, `elasticache`, `dynamodb`, `sqs`, `ecr`, `k8s-bootstrap` e `addons`; backend S3 com `use_lockfile`.
- **GitOps** em `gitops/` (YAML puro, sem Secrets e sem Namespace) e **ArgoCD** em `argocd/` (6 Applications com `prune` e `selfHeal`).
- **CI** em `.github/workflows/` (5 workflows).
- **Testes novos**: `auth-service/auth_test.go`, `flag-service/test_app.py`, `targeting-service/test_app.py`.
- **Lint**: `auth-service/.golangci.yml`, `evaluation-service/.golangci.yml` e `.flake8` em `flag-service`, `targeting-service` e `analytics-service`.
- **Correção de CVE**: `auth-service/go.mod` e `go.sum` atualizam `golang.org/x/crypto` de v0.20.0 para v0.31.0 (CVE-2024-45337) e `golang.org/x/text` de v0.14.0 para v0.21.0.
- **Exclusões do gosec** no `ci-evaluation.yml`: `-exclude=G703,G704` (decisão do usuário; ver [seguranca-sast.md](seguranca-sast.md)).
- Nenhum código de produção dos serviços foi alterado.
- `kubernetes/` (Fase 2) foi mantido intacto como legado. A fonte de verdade agora é `gitops/`.

## 16. Decisões (D1 a D4)

**D1. Segredos criados pelo Terraform.** `random_password` gera as senhas dos 3 RDS (sem caracteres especiais, para não quebrar a `DATABASE_URL`) e a `MASTER_KEY` (48 caracteres); o provider `kubernetes` cria os Secrets. Funciona no Academy sem IAM. Alternativas descartadas: Secrets manuais (fora do Terraform e fácil de errar), Sealed Secrets (exige controller, `kubeseal` e guardar a chave do controller) e External Secrets com Secrets Manager (exige IRSA/IAM, bloqueado no Academy). O ArgoCD nunca vê Secrets, pois `gitops/` não os contém e o `prune` não os remove.

**D2. `SERVICE_API_KEY` do evaluation por Job PostSync do ArgoCD.** A chave só existe depois que o auth está no ar. O Job em `gitops/auth/bootstrap-service-key.yaml` usa a `MASTER_KEY` de `auth-secrets`, cria a chave pela API do auth e grava o Secret `evaluation-api-key`. Esse Secret é separado de `evaluation-secrets` de propósito: o Terraform é dono de um e o Job do outro, sem conflito. O RBAC usado é o do Kubernetes (Role e RoleBinding), não IAM. Nenhum código dos serviços mudou.

**D3. Nós do EKS em subnets públicas.** Nós em subnets privadas precisam de NAT Gateway (cerca de US$ 33 por mês) ou VPC endpoints pagos para puxar imagens, o que gasta o crédito do Academy. Compensação: RDS e ElastiCache em subnets privadas, `publicly_accessible = false` e security groups que só aceitam 5432/6379 vindos do security group do cluster. Para migrar depois: ligue `enable_nat_gateway = true` e troque as subnets do node group para as privadas.

**D4. Outras decisões.**

- **ArgoCD, NGINX Ingress e metrics-server** por `helm_release`. As Applications são aplicadas com o provider `gavinbunney/kubectl`, porque `kubernetes_manifest` falharia no primeiro `plan` (o CRD ainda não existe).
- **Imagem com placeholder** no Git e reescrita pelo CI (seção 8).
- **Tag** `v1.0.0-<sha7>`.
- **SAST:** gosec e bandit não têm nível "CRÍTICO"; o maior é HIGH. O pipeline falha em HIGH e o Trivy falha em CRITICAL com `--ignore-unfixed`.
- **Credenciais dos pods** (SQS e DynamoDB) vêm da `LabRole` pelo perfil de instância dos nós.

**Desvios conscientes do plano original:**

- O **namespace `togglemaster` é criado pelo Terraform**, não por `gitops/`. Os Secrets precisam dele antes do primeiro sync e assim não há dois donos.
- Existe uma **6ª Application** (`togglemaster-shared`) para o conteúdo compartilhado (`gitops/shared/configmap.yaml` e `gitops/shared/ingress.yaml`).
- O Terraform cria também o Secret auxiliar `db-init-credentials`, os ConfigMaps `db-init-<serviço>-sql` e os Jobs `db-init-*`.
- `kubernetes/` permanece como legado da Fase 2.
- O CI usa `concurrency` por serviço (`gitops-update-<serviço>`), não um grupo único, porque um grupo único descartaria jobs pendentes de outros serviços. A corrida de `git push` é resolvida com `git pull --rebase` e até 5 tentativas.
