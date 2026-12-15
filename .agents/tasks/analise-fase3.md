# Análise do ToggleMaster para a Fase 3 (Tech Challenge PosTech)

Investigação somente leitura. Nenhum arquivo do projeto foi alterado, nada foi commitado e nada foi criado na AWS.

## 1. Resumo executivo

A Fase 2 está funcional (Docker Compose local + manifestos K8s para EKS), mas **a Fase 3 está praticamente toda por fazer**. O repositório não tem Terraform, não tem `.github/` (nenhum pipeline), não tem GitOps nem ArgoCD, e os manifestos prendem a imagem ao ECR de uma conta específica com a tag fixa `fase2`. O próprio README (seção de limites da implantação) admite que a infraestrutura "não está integralmente declarada como IaC" e que não há GitOps com Argo CD.

Pontos principais:

- **Segredos:** o repositório não contém segredos reais de produção. Os Secrets K8s (`auth-secrets`, `flag-secrets`, `targeting-secrets`, `evaluation-secrets`) são referenciados via `secretKeyRef`, mas nenhum manifesto os cria. O `kubectl create secret` é manual. Para a Fase 3 é preciso um método seguro e automatizado (ver seção 5).
- **Dados fixos de uma conta AWS:** o ID de conta `453289458005` aparece nos 5 `deployment.yaml` e no `configmap.yaml` (`AWS_SQS_URL`). Você não tem essa conta, então tudo isso precisa ser trocado.
- **Testes e lint:** só o `evaluation-service` (Go) e o `analytics-service` (Python) têm testes. Auth, Flag e Targeting não têm nenhum. O job "Build & Unit Test" precisa tolerar isso (`go build`/`go vet`/`pytest` com ausência de testes) ou ganhar testes mínimos.
- **Banco:** o Compose usa 2 instâncias Postgres (`flag-db` hospeda `flags_db` e `targeting_db`). A Fase 3 pede **3 RDS**. Os scripts SQL já suportam bancos separados, mas é preciso ajustar o provisionamento.
- **Decisão pendente que bloqueia o Terraform:** AWS Academy ou conta pessoal (seção 8).

## 2. Estrutura atual do repositório

Raiz: `c:\Users\gabrielbrisola-mtz\Downloads\ToggleMaster\ToggleMaster`. Remote: `origin https://github.com/RaiTulik/ToggleMaster.git` (um fork/repo de terceiro; você precisará de um repo seu). Branch `main`; existem também `origin/feature/aws-portability` e `origin/fix/ambiente-local`. Último commit: `a2aa954 docs: document AWS deployment and phase 2 validation`.

| Pasta | Linguagem | Porta | Dockerfile | Testes | Observação |
|---|---|---|---|---|---|
| `auth-service/` | Go (`go.mod` diz 1.21; Dockerfile usa `golang:1.26-bookworm`) | 8001 | multi-stage, `FROM scratch`, USER 10001 | **nenhum** | usa pgx v4.18.3, `golang.org/x/crypto v0.20.0` |
| `flag-service/` | Python 3.12 / Flask | 8002 | `python:3.12-slim-bookworm`, gunicorn, USER 10001 | **nenhum** | |
| `targeting-service/` | Python 3.12 / Flask | 8003 | idem flag | **nenhum** | |
| `evaluation-service/` | Go | 8004 | multi-stage, scratch | `handlers_test.go`, `sqs_test.go` | go-redis v8.11.5, `aws-sdk-go v1.51.10` |
| `analytics-service/` | Python 3.12 / Flask | 8005 | slim + gunicorn.conf.py | `test_app.py` | `boto3==1.26.50` (antiga) |
| `kubernetes/` | YAML | | | | `namespace.yaml`, `ingress.yaml`, `shared/configmap.yaml`, e por serviço `deployment.yaml`/`service.yaml` (+ `hpa.yaml` em evaluation e analytics) |
| `local/`, `compose.yml`, `scripts/` | | | | | ambiente local, ElasticMQ, DynamoDB local, SQLs de usuários de banco |

Não existem: `.github/`, `terraform/`, `helm/`, repo ou pasta GitOps, `.golangci.yml`, `.flake8`, configuração do SonarCloud. `.gitignore` já ignora `.env`; falta ignorar `*.tfstate`, `.terraform/` e `*.tfvars`.

Healthchecks (úteis para probes e smoke test): todos expõem `/health` e `/ready`.

## 3. Tabela de gaps por requisito

| # | Requisito Fase 3 | Existe hoje | Falta / ajustar | Arquivos |
|---|---|---|---|---|
| 1a | Terraform: VPC, subnets públicas/privadas, IGW, route tables | nada | criar módulo `vpc` (NAT é opcional e custa; ver seção 7) | novo `terraform/modules/vpc` |
| 1b | EKS + node group | só README descreve o EKS criado à mão | módulo `eks`. No Academy, usar `data "aws_iam_role" "lab"` com nome `LabRole` para cluster e nodes, sem criar IAM | novo `terraform/modules/eks` |
| 1c | 3 RDS PostgreSQL | 2 Postgres só no Compose | módulo `rds` com `for_each` (auth, flag, targeting). Subnet group privado, security group liberando 5432 só do SG dos nodes. Criar tabelas com `auth-service/db/init.sql`, `flag-service/db/init.sql`, `targeting-service/db/init.sql` | novo módulo; SQLs existentes |
| 1d | 1 ElastiCache Redis | nada (Compose tem Redis) | módulo `elasticache`, porta 6379, SG só dos nodes | novo |
| 1e | DynamoDB `ToggleMasterAnalytics` | só `local/init-dynamodb.py` | `aws_dynamodb_table` com chave hash `event_id` (string). Nome da tabela já vem de `AWS_DYNAMODB_TABLE` no ConfigMap | `local/init-dynamodb.py` mostra o schema |
| 1f | 1 fila SQS | nome `togglemaster-events` + DLQ `togglemaster-events-dlq` no README, redrive após 5 recebimentos | `aws_sqs_queue` + DLQ com `maxReceiveCount = 5` | `local/elasticmq.conf` (referência) |
| 1g | 5 repositórios ECR | repos existem à mão em `togglemaster/<svc>` | `aws_ecr_repository` x5 (mesmo padrão de nome `togglemaster/<svc>`) | novo |
| 1h | Backend remoto S3 | nada | bloco `backend "s3"` com `use_lockfile = true` (exige Terraform >= 1.10). O bucket precisa existir antes do `init`, criado por CLI | novo `terraform/backend.tf` |
| 2a | CI por serviço (PR + push main) | nada | 5 workflows com `paths:` filtrando a pasta do serviço | novo `.github/workflows/ci-<svc>.yml` |
| 2b | Build & Unit Test | Go: `go build`/`go test` possíveis; Python: só analytics tem teste | Go: `go build ./... && go test ./...`. Python: `pip install -r requirements.txt` + `pytest` (flag e targeting não têm testes; ver decisão 9) | |
| 2c | Lint | nada | Go: `golangci-lint`. Python: `flake8`. Pode haver achados na primeira execução | |
| 2d | SCA + SAST, falhar em CRÍTICA | nada | SCA: `trivy fs --severity CRITICAL --exit-code 1`. SAST: `gosec` (Go), `bandit` (Python) ou SonarCloud | |
| 2e | Docker build, Trivy na imagem, login ECR, push com tag do commit | Dockerfiles prontos | job de imagem com `aws-actions/configure-aws-credentials`, `amazon-ecr-login`, tag `v1.0.0-<sha7>`. O Trivy da imagem roda **antes** do push | |
| 3a | Repo/pasta GitOps só com manifestos | `kubernetes/` tem os YAML, mas misturado ao código | decidir monorepo (pasta `gitops/`) ou repo separado | `kubernetes/**` |
| 3b | ArgoCD no EKS | não existe | instalar via Helm (`argo/argo-cd`) ou Terraform `helm_release` | novo |
| 3c | CI atualiza tag no `deployment.yaml` | tag fixa `:fase2` | passo final do CI faz `sed`/`yq` na linha `image:` e commit/push no repo GitOps. Precisa de token (PAT) se o repo for separado; em monorepo, `GITHUB_TOKEN` com `contents: write` e cuidado com loop de CI | `kubernetes/*/deployment.yaml` |
| 3d | ArgoCD com sync automático (5 serviços) | nada | 5 `Application` (ou 1 app-of-apps) com `syncPolicy.automated` (`prune`, `selfHeal`) | novo `argocd/` |
| 4a | Credenciais em texto puro | Secrets não versionados, mas criados manualmente | ver seção 5 | |
| 4b | `kubectl apply` manual | README seção de deploy | substituído pelo ArgoCD | `README.md` |
| 4c | Vulnerabilidades não detectadas | nada | itens 2d e Trivy | |
| 4d | Ambiente manual | README | Terraform + CI/CD | |

## 4. Problemas encontrados (com evidência)

1. **ID de conta AWS fixo e tag fixa `fase2`.** `kubernetes/{auth,flag,targeting,evaluation,analytics}/deployment.yaml` usam `image: 453289458005.dkr.ecr.us-east-1.amazonaws.com/togglemaster/<svc>:fase2`. Para GitOps o ID da conta precisa ser o seu e a tag tem de ser atualizada pelo CI. `imagePullPolicy: IfNotPresent` com tag mutável é arriscado; com tag por commit isso deixa de ser problema.
2. **URL da SQS fixa de outra conta.** `kubernetes/shared/configmap.yaml`: `AWS_SQS_URL: https://sqs.us-east-1.amazonaws.com/453289458005/togglemaster-events`. Precisa vir do output do Terraform (`aws_sqs_queue.url`).
3. **Secrets sem manifesto/gestão.** Os deployments leem `auth-secrets` (`DATABASE_URL`, `MASTER_KEY`), `flag-secrets` (`DATABASE_URL`), `targeting-secrets` (`DATABASE_URL`) e `evaluation-secrets` (`REDIS_URL`, `SERVICE_API_KEY`). Com ArgoCD, um Secret em texto puro no Git é inaceitável. O `SERVICE_API_KEY` só é válido depois de criada uma chave no Auth (hoje `local/init-service-key.py` faz isso usando `MASTER_KEY`).
4. **Acesso ao SQS e DynamoDB por pods.** Os deployments não definem ServiceAccount nem credenciais AWS. O `evaluation-service` envia à SQS e o `analytics-service` consome a SQS e escreve no DynamoDB, então os pods precisam de permissão. No Academy os nós usam a `LabRole`, que já tem acesso; confirme na sua sessão. Fora do Academy exigiria IRSA/Pod Identity (cria IAM).
5. **Ingress.** `kubernetes/ingress.yaml` usa `ingressClassName: nginx` e só expõe `/evaluate`. Exige o NGINX Ingress Controller instalado (não faz parte do repo), e o Metrics Server para os HPAs (`evaluation/hpa.yaml`, `analytics/hpa.yaml`). Ambos precisam ser instalados (Helm, manual ou Terraform), ou o ArgoCD pode gerenciá-los.
6. **`sslmode`.** O Compose usa `?sslmode=disable` nas `DATABASE_URL`. No RDS, defina `sslmode=require` (ou `disable` se a versão do RDS não forçar SSL; RDS Postgres 15+ costuma forçar `rds.force_ssl`). Registre na montagem da URL. Não confirmei o comportamento do código com SSL; valide ao testar.
7. **Dependências possivelmente vulneráveis (a confirmar com Trivy, não executado aqui):**
   - `analytics-service/requirements.txt`: `boto3==1.26.50` (2023, antiga).
   - `evaluation-service/go.mod`: `github.com/aws/aws-sdk-go v1.51.10` (SDK v1 em fim de suporte), `golang.org/x/net v0.21.0`, `golang.org/x/sys v0.17.0`.
   - `auth-service/go.mod`: `golang.org/x/crypto v0.20.0`, `golang.org/x/text v0.14.0` (versões de início de 2024, com CVEs conhecidos publicados depois; severidade a confirmar).
   - `go.mod` declara `go 1.21` enquanto o Dockerfile usa `golang:1.26-bookworm`. Confirme se essa tag de imagem existe no Docker Hub antes do CI; se não, o build falha.
   - Imagens base Python/Debian podem trazer CVEs; Trivy dirá se há CRÍTICAS. Como o pipeline deve falhar em CRÍTICA, o primeiro run pode falhar e exigir atualização de dependências.
8. **Dockerfiles.** Já rodam como usuário não root (10001), o que é bom. Go usa `scratch`, então Trivy da imagem só enxerga o binário. Os 3 Dockerfiles Python não têm `HEALTHCHECK` (os probes K8s cobrem isso).
9. **Postgres do Compose compartilhado.** `compose.yml` aponta `targeting-service` para `flag-db` (`@flag-db:5432/targeting_db`). No RDS serão instâncias separadas; `scripts/configure-flag-targeting-access.sql` e `scripts/init-targeting.sql` assumem uma única instância com os dois bancos e `\connect`. Para 3 RDS, é preciso rodar `targeting-service/db/init.sql` e a criação de usuário no RDS do targeting separadamente (o script atual não serve direto; precisa de variante).
10. **Segredos locais no repo.** `.env.example` traz apenas valores locais de exemplo (`local_auth_123`, `local_master_123`). Não são reais, mas **não reutilize** em AWS.
11. **README desatualizado após a Fase 3.** Descreve `kubectl apply` manual e diz que GitOps/IaC não existem.

## 5. Como tratar segredos (opções, sem decidir)

| Opção | Funciona no Academy? | Observação |
|---|---|---|
| A. Terraform gera senhas aleatórias (`random_password`), grava no tfstate (S3 criptografado) e cria os Secrets K8s via provider `kubernetes` | sim | simples; o state contém as senhas, então o bucket precisa de criptografia e acesso restrito |
| B. Secrets criados uma vez por `kubectl create secret` a partir de variáveis locais, fora do Git | sim | manual, mas nada vai ao Git; combina com ArgoCD (o ArgoCD ignora Secrets que não gerencia) |
| C. Sealed Secrets (Bitnami): Secret cifrado commitado no Git | sim | totalmente GitOps; instala um controller |
| D. External Secrets Operator + AWS Secrets Manager | depende: precisa de IAM/IRSA, difícil no Academy | mais correto em produção |

## 6. Variáveis, segredos e configurações necessárias

### 6.1 Variáveis de ambiente que cada serviço lê (do código)

| Serviço | Variáveis | Origem |
|---|---|---|
| auth | `PORT`, `DATABASE_URL`, `MASTER_KEY` | Secret `auth-secrets` |
| flag | `PORT`, `DATABASE_URL`, `AUTH_SERVICE_URL` | Secret `flag-secrets` + ConfigMap |
| targeting | `PORT`, `DATABASE_URL`, `AUTH_SERVICE_URL` | Secret `targeting-secrets` + ConfigMap |
| evaluation | `PORT`, `REDIS_URL`, `SERVICE_API_KEY` (ou `SERVICE_API_KEY_FILE`), `FLAG_SERVICE_URL`, `TARGETING_SERVICE_URL`, `AWS_SQS_URL`, `AWS_REGION`; opcional `AWS_SQS_ENDPOINT` (local) | Secret `evaluation-secrets` + ConfigMap |
| analytics | `PORT`, `AWS_REGION`, `AWS_SQS_URL`, `AWS_DYNAMODB_TABLE`; opcionais `AWS_SQS_ENDPOINT`, `AWS_DYNAMODB_ENDPOINT` (local) | ConfigMap |

### 6.2 Entradas do Terraform (sugeridas)

| Variável | Para quê | Como obter |
|---|---|---|
| `region` | `us-east-1` (o Academy só permite `us-east-1` e `us-west-2`) | fixo |
| `lab_role_name` | `LabRole` (se Academy) | console IAM > Roles; ou `aws iam get-role --role-name LabRole` |
| `state_bucket` | nome do bucket S3 do backend (único globalmente) | você cria por `aws s3api create-bucket` |
| `db_username` / `db_password` (3 bancos) | RDS | você inventa (mín. 8 caracteres; sem `/`, `@`, `"` e espaço) ou usa `random_password` |
| `instance_class`, `node_instance_type`, `desired_size` | custo | ver seção 7 |
| `redis_node_type` | custo | `cache.t3.micro` |

### 6.3 GitHub Secrets / Variables (repositório > Settings > Secrets and variables > Actions)

| Nome | Obrigatório | Como obter |
|---|---|---|
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | sim | Academy: botão "AWS Details" > "Show" no Learner Lab. **Expiram a cada sessão (~4h)**, então é preciso atualizar os 3 secrets toda vez que iniciar o lab |
| `AWS_REGION` (variable) | sim | `us-east-1` |
| `AWS_ACCOUNT_ID` (variable) | sim, para montar o endereço do ECR | `aws sts get-caller-identity --query Account --output text` |
| `ECR_REPOSITORY_PREFIX` (variable, `togglemaster`) | opcional | fixo |
| `SONAR_TOKEN` | só se escolher SonarCloud | sonarcloud.io > My Account > Security > Generate Token; também precisa criar a organização/projeto e `SONAR_ORGANIZATION`/`SONAR_PROJECT_KEY` |
| `GITOPS_TOKEN` | só se o repo GitOps for separado (ou se o branch main for protegido) | GitHub > Settings > Developer settings > Fine-grained token, com `Contents: Read and write` no repo GitOps |
| `GITOPS_REPO` (variable) | repo separado | `usuario/togglemaster-gitops` |

### 6.4 Valores para criar Secrets K8s (fora do Git)

`auth-secrets`: `DATABASE_URL` (`postgres://USER:SENHA@<endpoint-rds-auth>:5432/auth_db?sslmode=...`), `MASTER_KEY` (string longa aleatória: `openssl rand -hex 32`).
`flag-secrets` e `targeting-secrets`: `DATABASE_URL` de cada RDS (`flags_db`, `targeting_db`).
`evaluation-secrets`: `REDIS_URL` (`redis://<endpoint-elasticache>:6379`), `SERVICE_API_KEY` (gerada pelo Auth via `POST /admin/keys` usando a `MASTER_KEY`, conforme README e `local/init-service-key.py`).

### 6.5 Credenciais do ArgoCD

Senha inicial do admin: `kubectl -n argo cd get secret argocd-initial-admin-secret` (namespace `argocd`) decodificada de base64. Para repo GitOps privado, o ArgoCD precisa de credencial (PAT ou deploy key).

## 7. Custos aproximados e riscos

Valores estimados em us-east-1, sem garantia (confira a calculadora AWS). O Academy tem orçamento fixo (geralmente US$ 50 a 100 de crédito) e a sessão desliga recursos como EC2 ao encerrar, mas **EKS, RDS, NAT e ElastiCache continuam consumindo crédito**.

| Recurso | Custo aproximado |
|---|---|
| EKS control plane | ~US$ 0,10/h (~US$ 73/mês) |
| 2 nós `t3.medium` | ~US$ 0,08/h (~US$ 60/mês) |
| NAT Gateway (se usado) | ~US$ 0,045/h + dados (~US$ 33/mês) |
| 3 RDS `db.t3.micro` | ~US$ 0,05/h no total (~US$ 36/mês) |
| ElastiCache `cache.t3.micro` | ~US$ 0,017/h (~US$ 12/mês) |
| NGINX Ingress (LoadBalancer) | ~US$ 0,025/h |
| SQS, DynamoDB on-demand, ECR | centavos |

Total ~US$ 0,40/h (~US$ 9/dia) ligado. **Faça `terraform destroy` ao terminar cada dia de trabalho** se o crédito for limitado.

Riscos principais:
- Credenciais do Academy expiram; um `terraform apply` longo (EKS leva 10 a 15 min) pode falhar no meio. O state remoto reduz o dano.
- O Academy pode restringir tipos de instância, versões do EKS, criação de IAM, OIDC provider e certos serviços. Valide com um `plan` curto.
- Nós em subnet privada exigem NAT (ou VPC endpoints) para puxar imagens do ECR; subnet pública nos nós evita o custo do NAT, mas é menos seguro. Decisão pendente.
- O bucket do backend S3 não pode ser criado pelo próprio Terraform que o usa (problema do ovo e da galinha). Crie-o por CLI.
- O primeiro CI provavelmente falhará no Trivy/lint por achados existentes.
- Loop de CI se o commit de atualização de tag disparar o próprio workflow: use `paths-ignore` na pasta GitOps ou `[skip ci]`.
- `terraform destroy` pode travar por Load Balancer criado pelo Ingress dentro da VPC: apague o Ingress/Service LoadBalancer antes.

## 8. Decisões em aberto (perguntas ao usuário, sem decidir)

1. **Academy ou conta pessoal?** Define se o Terraform usa a `LabRole` (data source) ou cria IAM. Qual região (Academy: `us-east-1` ou `us-west-2`)?
2. **Monorepo ou repo GitOps separado?** Monorepo é mais simples (token padrão), mas exige evitar loop de CI. Repo separado atende melhor ao enunciado ("repositório separado") e exige `GITOPS_TOKEN`.
3. **Qual repositório GitHub será o seu?** O remote atual é `RaiTulik/ToggleMaster`, que provavelmente não é seu. Fork ou repo novo?
4. **Helm ou YAML puro** (Kustomize) para o repo GitOps? YAML puro com `sed`/`yq` é o mais simples para atualizar a tag.
5. **SAST:** SonarCloud (precisa de conta e token), `gosec`/`bandit` (zero configuração)?
6. **SCA:** Trivy fs ou OWASP Dependency Check?
7. **Segredos:** qual opção da seção 5 (A, B, C ou D)?
8. **Nós do EKS em subnet pública ou privada com NAT?** (custo x segurança)
9. **Testes de Auth, Flag e Targeting:** o job "Unit Test" pode apenas compilar/validar sintaxe, ou você quer que sejam escritos testes mínimos?
10. **NGINX Ingress e Metrics Server:** instalar via Terraform (`helm_release`), por ArgoCD ou manualmente? Expor também `/flags` e `/rules` ou só `/evaluate`?
11. **Versionamento da tag:** padrão `v1.0.0-<sha7>` fixo ou derivado de tags Git?
12. **Região do bucket S3 e nome** (precisa ser único globalmente).
13. **Atualizar dependências desatualizadas** (boto3, aws-sdk-go, x/crypto etc.) como parte da Fase 3 se o Trivy acusar CRÍTICA?

## 9. Lista de ajustes priorizada

**P0 (bloqueiam tudo)**
1. Responder as decisões 1 a 3 (Academy/pessoal, repo GitHub).
2. Criar `terraform/` (backend S3 + módulos vpc, eks, rds x3, elasticache, dynamodb, sqs, ecr) e `.gitignore` para state/tfvars.
3. Trocar o ID de conta `453289458005` e a URL da SQS por valores do seu ambiente.

**P1 (requisitos centrais da Fase 3)**
4. Criar 5 workflows em `.github/workflows/` (build+teste, lint, SCA/SAST com falha em CRÍTICA, build/scan/push da imagem, atualização da tag GitOps).
5. Definir a pasta/repo GitOps e mover/copiar `kubernetes/` para lá, com Secrets fora do texto puro.
6. Instalar ArgoCD no EKS e criar as 5 Applications com sync automático.
7. Resolver Secrets (seção 5) e inicialização dos 3 bancos com os SQLs existentes (incluindo `SERVICE_API_KEY`).

**P2 (qualidade)**
8. Configurar `.golangci.yml` e `.flake8`/`bandit`.
9. Atualizar dependências com CVE CRÍTICA acusada pelo Trivy.
10. Adicionar testes mínimos nos serviços sem teste.
11. Atualizar README (seção de deploy) para refletir o novo fluxo; instruções em pt-BR.

## 10. Plano de execução passo a passo (iniciante)

Nada abaixo foi executado. Cada fase deve ser confirmada antes da próxima.

**Fase 0: preparar a máquina**
1. Instalar: Git, AWS CLI v2, Terraform (>= 1.10 para `use_lockfile`), kubectl, Helm, Docker Desktop (opcional, para testar builds locais). Confirme com `aws --version`, `terraform -version`, `kubectl version --client`, `helm version`.
2. Criar o seu repositório no GitHub (fork ou novo) e apontar o `origin` para ele (**só mexa no remote com sua autorização**; nenhum commit/push será feito sem você pedir).

**Fase 1: acesso à AWS**
3. Academy: iniciar o Learner Lab, abrir "AWS Details", copiar as 3 credenciais para `~/.aws/credentials` (perfil `default`) ou variáveis de ambiente `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`; região `us-east-1`.
4. Validar: `aws sts get-caller-identity` (mostra o Account ID) e `aws iam get-role --role-name LabRole` (confirma a LabRole).

**Fase 2: backend e infraestrutura**
5. Criar o bucket do state: `aws s3api create-bucket --bucket <nome-unico> --region us-east-1`, ativar versionamento e criptografia.
6. Escrever o Terraform (parte a ser implementada depois desta análise, com sua aprovação).
7. `terraform init`, `terraform validate`, `terraform plan` (revisar com você), depois `terraform apply`. O EKS leva ~15 min.
8. `aws eks update-kubeconfig --name <cluster> --region us-east-1`; `kubectl get nodes`.
9. Anotar os outputs: endpoints dos RDS, Redis, URL da SQS, URLs do ECR.

**Fase 3: banco, segredos e imagens**
10. Inicializar as tabelas dos 3 RDS com os `db/init.sql` (por um pod `postgres` temporário no cluster, pois o RDS fica em subnet privada) e criar os usuários de aplicação adaptando `scripts/configure-*.sql`.
11. Criar os Secrets (seção 5/6.4). Gerar a `SERVICE_API_KEY` pelo Auth depois que ele estiver no ar.
12. Cadastrar GitHub Secrets/Variables (seção 6.3).
13. Rodar o primeiro push na main para o CI construir e enviar as 5 imagens ao ECR (ou `docker build/push` manual na primeira vez).

**Fase 4: GitOps**
14. Instalar NGINX Ingress e Metrics Server (se decidido).
15. Instalar o ArgoCD: `helm repo add argo https://argoproj.github.io/argo-helm` e `helm install argocd argo/argo-cd -n argocd --create-namespace`.
16. Ler a senha inicial, acessar por `kubectl port-forward svc/argocd-server -n argocd 8080:443`.
17. Aplicar as 5 `Application` apontando para o repo GitOps (`syncPolicy.automated`).
18. Validar: `kubectl get pods -n togglemaster`, `/health` e `/ready`, e um fluxo `POST /evaluate` via Ingress.

**Fase 5: validar a esteira**
19. Abrir um PR (testa CI sem push de imagem) e depois merge na main (build, scan, push, atualização de tag, sync do ArgoCD). Conferir que o pod passou a usar a nova tag.
20. Fazer uma vulnerabilidade proposital em branch de teste para provar que o pipeline falha em CRÍTICA (opcional, para o vídeo/evidência).
21. Encerrar: `terraform destroy` (depois de remover Ingress/LoadBalancer) para parar custos.

## 11. Conclusões e recomendações

- O trabalho é grande, mas bem delimitado: Terraform, pipelines, GitOps/ArgoCD e tratamento de segredos. O código dos 5 serviços em si praticamente não precisa mudar, salvo atualização de dependências se o Trivy acusar CRÍTICAS.
- Antes de qualquer implementação, preciso das respostas às decisões 1, 2, 3, 5 e 7, que mudam diretamente os arquivos criados.
- Recomendação não vinculante: Academy com `LabRole`, monorepo com pasta `gitops/` para começar mais simples (ou repo separado se o enunciado exigir), SAST com `gosec`/`bandit`, YAML puro com `yq`, segredos criados fora do Git (opção B) ou Sealed Secrets (C).
- Itens que **não** pude confirmar por estar em modo somente leitura: severidade real das CVEs (precisa de Trivy), existência da imagem `golang:1.26-bookworm`, comportamento de SSL do RDS com os drivers, permissões exatas da `LabRole` na sua sessão, rota `/admin/keys` do Auth (README cita; não inspecionei o handler completo).
- Nenhum commit foi feito e nenhuma alteração foi feita no projeto, apenas este relatório.
