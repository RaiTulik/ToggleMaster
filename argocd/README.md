# ArgoCD: Applications do ToggleMaster

Esta pasta tem as `Application` do ArgoCD. Cada uma observa uma pasta de `gitops/` neste repositório e aplica os manifestos no namespace `togglemaster`, com sincronização automática (`prune` e `selfHeal`).

| Arquivo | Caminho observado |
|---|---|
| `application-auth.yaml` | `gitops/auth` (inclui o Job PostSync que gera a chave do evaluation) |
| `application-flag.yaml` | `gitops/flag` |
| `application-targeting.yaml` | `gitops/targeting` |
| `application-evaluation.yaml` | `gitops/evaluation` |
| `application-analytics.yaml` | `gitops/analytics` |
| `application-shared.yaml` | `gitops/shared` (ConfigMap `togglemaster-config` e Ingress) |

## Placeholder do repositório

Em todos os arquivos, `repoURL` vale `https://github.com/SEU_USUARIO/SEU_REPOSITORIO.git`. É um placeholder e não deve ser aplicado assim. O Terraform substitui esse valor pela variável `gitops_repo_url` ao criar as Applications. Se for aplicar um arquivo manualmente com `kubectl apply`, troque o placeholder pela URL real do seu repositório antes.

## O que o ArgoCD não gerencia

- O namespace `togglemaster`, os Secrets (`auth-secrets`, `flag-secrets`, `targeting-secrets`, `evaluation-secrets`) e o ConfigMap `togglemaster-infra` são criados pelo Terraform. Por isso `gitops/` não tem nenhum `Secret`, e o `prune` não os remove.
- O Secret `evaluation-api-key` é criado pelo Job PostSync `bootstrap-service-key`, que roda após cada sync do `auth-service`. Para rodá-lo de novo: `argocd app sync auth-service` (ou sync pela UI).
