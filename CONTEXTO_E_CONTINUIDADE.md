# ToggleMaster – Fase 3: contexto e continuidade

Documento para continuar o trabalho em outra máquina, sem o Kiro. Leia este arquivo primeiro. Ele resume o enunciado, as regras, as decisões, o que foi feito, o que foi testado, o que falta e como seguir. Se for usar outro assistente de IA, entregue este arquivo junto com o projeto (há um prompt pronto na seção 10).

## 1. O que é o projeto

O ToggleMaster tem 5 microsserviços:

| Serviço | Linguagem | Porta |
|---|---|---|
| auth-service | Go | 8001 |
| flag-service | Python (Flask) | 8002 |
| targeting-service | Python (Flask) | 8003 |
| evaluation-service | Go | 8004 |
| analytics-service | Python (Flask) | 8005 |

A Fase 2 (já existente) rodava com Docker Compose local e manifestos Kubernetes aplicados à mão no EKS (pasta `kubernetes/`, que continua intacta). A Fase 3 é o Tech Challenge da PosTech: automatizar infraestrutura e ciclo de vida com IaC, CI/CD, DevSecOps e GitOps.

## 2. Enunciado da Fase 3 (resumo)

1. **Terraform** (de preferência com módulos): VPC, subnets públicas e privadas, Internet Gateway, route tables; EKS com node groups; 3 RDS PostgreSQL; 1 ElastiCache Redis; 1 tabela DynamoDB `ToggleMasterAnalytics`; 1 fila SQS; 5 repositórios ECR. O state não pode ficar local: backend remoto em bucket S3 (opcional `use_lockfile`).
2. **CI (GitHub Actions)** para cada um dos 5 serviços, em Pull Request e push na main, com os jobs:
   - Build e teste unitário.
   - Lint (golangci-lint para Go, flake8 ou pylint para Python).
   - Security scan: SCA (Trivy em modo fs) e SAST (gosec para Go, bandit para Python). Vulnerabilidade CRÍTICA deve falhar o pipeline.
   - Docker build, scan da imagem com Trivy, login no ECR e push com tag do commit (exemplo `v1.0.0-a1b2c3d`).
3. **GitOps**: pasta ou repositório separado só com manifestos; ArgoCD instalado no EKS; o final do CI atualiza a tag da imagem no `deployment.yaml` do GitOps; o ArgoCD sincroniza sozinho e gerencia os 5 serviços.
4. **Problemas que a fase resolve**: `kubectl apply` manual, credenciais de banco em texto puro, vulnerabilidade que passou despercebida, ambiente criado à mão no console.
5. **Entregáveis**: vídeo de até 20 min (terraform plan/apply, pipeline falhando no passo de segurança e depois passando, pipeline atualizando a tag no GitOps, ArgoCD sincronizando), código no repositório (Terraform, workflows, manifestos), e relatório (.pdf ou .txt) com nomes dos participantes, links da documentação e do vídeo, resumo dos desafios e decisões, e print da estimativa de custos da AWS.

## 3. Regras e restrições combinadas (obrigatórias)

- **Ambiente: AWS Academy (Opção A).** O Terraform NÃO pode criar Roles ou Policies de IAM. Usar a `LabRole` existente (data source `aws_iam_role`) para o cluster EKS e os node groups. Região `us-east-1`.
- **Tudo gratuito ou coberto pelo crédito do Academy.** Nada de ferramenta paga.
- **Nunca fazer `git commit` sem autorização do dono do projeto, e sempre avisá-lo.** Também não fazer push nem alterar remotes sem pedir.
- **Responder e documentar em português (pt-BR).**
- O `origin` atual (`https://github.com/RaiTulik/ToggleMaster.git`) NÃO é do dono. Ele vai criar o próprio repositório no GitHub. Antes de qualquer push: `git remote set-url origin <url-do-novo-repo>`.
- Não rodar `terraform apply` ou `destroy` sem o dono estar ciente, porque gasta o crédito do Academy.
- Não inventar segredos reais. Nenhuma senha vai para o Git.

## 4. Decisões tomadas

| Tema | Decisão | Motivo |
|---|---|---|
| Branch | `Fase_ToggleMaster`, criada a partir da `main` no commit `a2aa954` | pedido do dono |
| GitOps | Pasta `gitops/` no mesmo repositório, YAML puro (sem Helm) | mais simples; o CI atualiza a tag com sed/yq |
| SAST | gosec (Go) e bandit (Python) | gratuitos e sem configuração externa |
| SCA | Trivy em modo fs (CRITICAL falha o pipeline) | gratuito |
| Segredos | Terraform gera senhas dos 3 RDS e a `MASTER_KEY` com `random_password` e cria os Secrets no cluster pelo provider `kubernetes`. State no S3 criptografado | funciona no Academy e não coloca senha no Git. Risco aceito: o state contém as senhas |
| `SERVICE_API_KEY` | Um Job PostSync do ArgoCD (`gitops/auth/bootstrap-service-key.yaml`) chama o auth e grava o Secret `evaluation-api-key` | a chave só existe depois que o auth está no ar |
| Nós do EKS | Subnets públicas | subnets privadas exigiriam NAT Gateway, que é pago |
| RDS e Redis | Subnets privadas | segurança, sem custo extra |
| Testes | Compilar e rodar testes; foram criados testes mínimos para auth, flag e targeting | esses 3 serviços não tinham testes |
| gosec no evaluation | `-exclude=G703,G704` apenas em `ci-evaluation.yml` | 5 achados de severidade alta, falsos positivos (host e caminho vêm de variáveis de ambiente). Documentado em `docs/fase3/seguranca-sast.md`. Se o avaliador exigir sem exclusões, remover a flag e tratar com `url.PathEscape` e `#nosec` justificado |
| Dependência | `golang.org/x/crypto` do auth atualizado para v0.31.0 | vulnerabilidade conhecida em versão antiga |

## 5. O que foi criado (89 arquivos novos e 3 alterados, tudo SEM commit)

| Pasta / arquivo | Conteúdo |
|---|---|
| `terraform/` | Backend S3 (`use_lockfile = true`), `providers.tf`, `variables.tf`, `outputs.tf`, `main.tf`, `terraform.tfvars.example`, `backend.hcl.example`, `.terraform.lock.hcl` e `scripts/criar-bucket-tfstate.ps1` e `.sh` |
| `terraform/modules/` | 9 módulos: vpc, eks, rds (3 instâncias), elasticache, dynamodb, sqs, ecr, `addons` (instala via Helm o ingress-nginx, o metrics-server e o ArgoCD, e cria as Applications do ArgoCD) e `k8s-bootstrap` (namespace, Secrets das aplicações, ConfigMap de infraestrutura e Job que inicializa as tabelas dos 3 bancos) |
| `.github/workflows/` | `ci-auth.yml`, `ci-flag.yml`, `ci-targeting.yml`, `ci-evaluation.yml`, `ci-analytics.yml` |
| `gitops/` | Manifestos dos 5 serviços e `shared/` (ConfigMap, Ingress, namespace). A linha `image:` de cada deployment é atualizada pelo CI |
| `argocd/` | 6 Applications com sync automático (prune e selfHeal) e `README.md` |
| Testes novos | `auth-service/auth_test.go`, `flag-service/test_app.py`, `targeting-service/test_app.py` |
| Configs de lint | `.golangci.yml` (auth, evaluation) e `.flake8` (flag, targeting, analytics) |
| `docs/fase3/` | `README.md` (passo a passo), `seguranca-sast.md`, `testes.md` |
| `README.md` (raiz) | Atualizado para o novo fluxo |
| `auth-service/go.mod` e `go.sum` | Atualização do `x/crypto` |
| `.agents/tasks/` | Material de análise e planejamento (ver seção 9) |

Os arquivos dos serviços (código de produção) não foram reescritos. `kubernetes/` (Fase 2) foi mantida como estava.

## 6. O que foi testado localmente (e o que NÃO foi)

**Rodou e passou:**
- `go build`, `go vet`, `go test` nos serviços Go; `pytest` nos serviços Python (incluindo os testes novos).
- `golangci-lint`, `flake8`, `bandit`, `gosec` (evaluation com a exclusão acima) e `trivy fs`.
- `actionlint` nos 5 workflows (sem shellcheck) e parse dos YAMLs. `kubectl --dry-run` nos manifestos de `gitops/`.
- Terraform: `fmt -recursive`, `init -backend=false` e `validate` ("Success! The configuration is valid."). Esses três comandos foram rodados pelo dono.
- Revisão de código: veredito APROVADO, com 6 observações de severidade baixa (`.agents/tasks/fase3/review.json`).

**NÃO foi testado (nada disso rodou, não há como saber se funciona):**
- `terraform plan` e `terraform apply` (não houve credenciais AWS).
- Se o EKS na versão configurada (`kubernetes_version`, padrão 1.32) existe no Academy, e as permissões da LabRole para EKS, RDS e ElastiCache.
- Execução dos workflows no GitHub, build das imagens Docker, Trivy da imagem, push no ECR e o passo que atualiza a tag.
- Instalação do ArgoCD, sincronização e o Job PostSync que gera a `SERVICE_API_KEY`.
- O sistema completo de ponta a ponta na AWS.

## 7. Riscos e pontos de atenção conhecidos

1. **Providers dependem do EKS.** `kubernetes`, `helm` e `kubectl` usam host e CA do cluster. No primeiro apply pode dar erro de provider sem host. Solução: `terraform apply -target=module.vpc -target=module.eks` e depois `terraform apply` completo.
2. **Primeiro CI.** Os workflows só disparam em push na `main`, e o ArgoCD observa a `main`. Enquanto o primeiro CI não rodar, as imagens `v1.0.0-inicial` não existem no ECR e os pods ficam em `ImagePullBackOff`. O hook PostSync do auth só roda quando o auth estiver saudável. Se passar do prazo: `argocd app sync auth-service`.
3. **Credenciais do Academy expiram** (cerca de 4 h por sessão). Atualize os 3 GitHub Secrets `AWS_*` a cada sessão. Um `apply` longo (EKS leva cerca de 15 min) pode falhar no meio; o state remoto reduz o dano.
4. **Custo aproximado ligado**: cerca de US$ 0,40/h (~US$ 9/dia), principalmente EKS, nós, RDS e Redis. Rode `terraform destroy` ao fim de cada dia. Antes, apague Ingress e Services LoadBalancer, senão o destroy trava.
5. **Trivy pode acusar CRÍTICA nas dependências** (exemplos prováveis: `boto3==1.26.50`, `aws-sdk-go v1.51.10`). Se o primeiro CI falhar, atualize a dependência.
6. **`golang:1.26-bookworm` no Dockerfile** do auth e do evaluation: confirme que a tag existe no Docker Hub; se não existir, o build falha. O `go.mod` diz Go 1.21.
7. **O bucket do state não pode ser criado pelo próprio Terraform.** Use `terraform/scripts/criar-bucket-tfstate.ps1` (ou `.sh`) antes do `init`. O nome precisa ser único no mundo.
8. **O tfstate contém senhas.** Mantenha o bucket privado, versionado e criptografado (o script já configura). Nunca versionar `backend.hcl`, `terraform.tfvars` nem `*.tfstate`.
9. O `sslmode` das `DATABASE_URL` no RDS não foi confirmado com os drivers. Valide ao testar.
10. A variável `gitops_repo_url` do Terraform é obrigatória e não tem valor padrão. Informe a URL do seu repositório em `terraform.tfvars`. Se o repositório for privado, passe usuário e token por `TF_VAR_gitops_repo_username` e `TF_VAR_gitops_repo_token`.
11. O workflow só dá push na `main` pelo job `update-gitops` (permissão `contents: write`, commit com `[skip ci]`). Se a `main` tiver proteção de branch que exija PR, esse push falha; nesse caso desative a proteção ou ajuste o workflow.

## 8. O que falta fazer, em ordem

1. Instalar: Git, AWS CLI v2, Terraform (>= 1.10), kubectl, Helm (Docker é opcional).
2. Criar o repositório no GitHub e trocar o `origin`. Fazer o commit na branch `Fase_ToggleMaster` (o trabalho ainda NÃO está commitado).
3. Iniciar o Learner Lab e exportar as 3 credenciais de "AWS Details" (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`), região `us-east-1`. Conferir: `aws sts get-caller-identity` e `aws iam get-role --role-name LabRole`.
4. Criar o bucket do state com o script. Copiar `terraform/backend.hcl.example` para `terraform/backend.hcl` e colocar o nome do bucket. Copiar `terraform/terraform.tfvars.example` para `terraform/terraform.tfvars` e trocar `gitops_repo_url` pela URL do seu repositório. Ambos estão no `.gitignore`.
5. Em `terraform/`: `terraform init` com o `backend.hcl` (comando exato em `docs/fase3/README.md`), `terraform plan` (revisar) e `terraform apply`. Este apply também instala o ingress-nginx, o metrics-server e o ArgoCD, cria as Applications e os Secrets, e roda o Job de inicialização dos bancos.
6. `aws eks update-kubeconfig --name togglemaster --region us-east-1` (o nome do cluster vem de `cluster_name`) e `kubectl get nodes`.
7. Cadastrar os GitHub Secrets e Variables (seção 11) e fazer o push na `main`. O CI constrói e envia as 5 imagens e atualiza as tags em `gitops/`.
8. Validar: `kubectl get pods -n togglemaster`, a interface do ArgoCD (acesso em `argocd/README.md`) e os endpoints `/health`.
9. Gravar o vídeo: terraform plan/apply; um erro ou dependência vulnerável proposital falhando o pipeline e depois a correção; a tag sendo atualizada no GitOps; o ArgoCD sincronizando.
10. Gerar o print da estimativa de custos (Calculadora AWS) e o relatório de entrega.
11. `terraform destroy` ao terminar.

## 9. Material de análise e planejamento (`.agents/tasks/`)

| Arquivo | Para que serve |
|---|---|
| `analise-fase3.md` | Análise inicial do projeto: gaps, problemas, variáveis, custos, decisões em aberto e plano |
| `fase3/plan.md` | Plano de implementação e decisões fechadas |
| `fase3/task.json` e `context.json` | Tarefa e contexto estruturados |
| `fase3/features/FEAT-001..004.json` | Registro de cada parte implementada (001 GitOps, 002 Terraform, 003 CI e testes, 004 documentação) com achados |
| `fase3/integration-log.md` | Log da integração entre as partes |
| `fase3/review.json` | Veredito da revisão (APROVADO) e as 6 observações |

Não é obrigatório versionar `.agents/` no Git. É material de apoio.

## 10. Prompt para outro assistente de IA

> Leia `CONTEXTO_E_CONTINUIDADE.md`, `docs/fase3/README.md` e `.agents/tasks/analise-fase3.md`. Este projeto (ToggleMaster, Fase 3 da PosTech) já tem Terraform, workflows do GitHub Actions, GitOps e ArgoCD criados e validados localmente, mas nada foi executado na AWS. Respeite as regras da seção 3 (AWS Academy com LabRole, só recursos gratuitos ou do Academy, nunca commitar ou dar push sem minha autorização, responder em português). Ajude-me a executar os passos da seção 8, a interpretar os erros do `terraform plan/apply`, dos workflows e do ArgoCD e a corrigir o que falhar, sem refatorações fora do necessário.

## 11. Variáveis e segredos necessários

**GitHub (Settings > Secrets and variables > Actions)**

| Nome | Tipo | Como obter |
|---|---|---|
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Secrets | Learner Lab > AWS Details > Show. Expiram a cada sessão |
| `AWS_REGION` | Variable | `us-east-1` |

Esses são os únicos nomes que os workflows leem. O commit no GitOps usa o `GITHUB_TOKEN` automático, então não precisa de token extra.

**Terraform:** nome do bucket do state (`backend.hcl`), `region`, `cluster_name`, `lab_role_name` (`LabRole`), `gitops_repo_url` (obrigatória), `gitops_revision` (`main`) e, se o repositório for privado, `gitops_repo_username` e `gitops_repo_token`. Veja `terraform.tfvars.example`. As senhas dos bancos e a `MASTER_KEY` são geradas pelo Terraform.

## 12. Estado do Git neste momento do zip

- Branch atual: `Fase_ToggleMaster` (criada de `main` em `a2aa954`).
- Nenhum commit novo. Tudo está como alteração não commitada na pasta de trabalho.
- `origin` ainda aponta para `RaiTulik/ToggleMaster` (trocar antes do push).
