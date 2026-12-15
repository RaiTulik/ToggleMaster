# Segurança no CI: SCA, SAST, Trivy, gosec e bandit

Guia didático das verificações de segurança que rodam no job `security` (e no job `docker`) de cada workflow em `.github/workflows/ci-<serviço>.yml`.

## 1. SCA x SAST

| Sigla | Nome | O que analisa | Exemplo de achado |
|---|---|---|---|
| SCA | Software Composition Analysis | As **bibliotecas** que o projeto usa (`go.mod`, `requirements.txt`) e as imagens Docker | `golang.org/x/crypto v0.20.0` tem a CVE-2024-45337 |
| SAST | Static Application Security Testing | O **código que você escreve**, sem executá-lo | Senha fixa no código, SQL montado por concatenação, uso de `exec` |

Resumo: o SCA procura problemas conhecidos em código dos outros. O SAST procura padrões inseguros no seu código.

## 2. Ferramentas usadas

| Ferramenta | Tipo | Serviços | Onde roda | Falha o pipeline quando |
|---|---|---|---|---|
| Trivy `fs` | SCA | os 5 | job `security` | achado `CRITICAL` com correção publicada |
| gosec | SAST | auth, evaluation (Go) | job `security` | achado de severidade `HIGH` |
| bandit | SAST | flag, targeting, analytics (Python) | job `security` | achado de severidade `HIGH` |
| Trivy imagem | SCA | os 5 | job `docker`, antes do push | achado `CRITICAL` com correção publicada |

### Trivy

O Trivy lê os arquivos de dependências (modo `fs`) ou as camadas da imagem Docker (modo imagem) e compara cada pacote com bancos públicos de CVEs. No CI roda com `--severity CRITICAL --ignore-unfixed --exit-code 1`:

- `--severity CRITICAL`: só os achados críticos derrubam o pipeline.
- `--ignore-unfixed`: ignora CVE sem versão corrigida publicada, porque não há o que atualizar.
- `--exit-code 1`: faz o comando devolver erro e o job falhar.

### gosec

O gosec lê o código Go (árvore sintática) e aplica regras identificadas por código, como `G101` (credencial fixa) ou `G201` (SQL montado por texto). No CI: `gosec -severity high ./...`.

### bandit

O bandit faz o mesmo para Python, com regras `B1xx` a `B7xx` (por exemplo `B602`, `subprocess` com `shell=True`). No CI: `bandit -r . -lll -x ./test_app.py`. Cada `l` aumenta o filtro de severidade: `-lll` mostra só HIGH.

## 3. Níveis de severidade e por que o gate é assim

O Trivy usa `UNKNOWN`, `LOW`, `MEDIUM`, `HIGH` e `CRITICAL`. O gosec e o bandit só têm `LOW`, `MEDIUM` e `HIGH`: **não existe nível "crítico" nessas duas ferramentas**. Por isso o critério equivalente é:

- Trivy (fs e imagem): falha em **CRITICAL**.
- gosec e bandit: falha em **HIGH**, o nível máximo que eles reportam.

Achados menores aparecem como informação, mas não bloqueiam. A ideia é um gate que pare problemas graves sem travar o trabalho diário. Você pode endurecer depois (por exemplo, incluir `HIGH` no Trivy) quando o código estiver limpo.

## 4. Rodar localmente no Windows

Execute dentro da pasta do serviço.

### Trivy

```powershell
winget install AquaSecurity.Trivy
trivy fs --severity CRITICAL --ignore-unfixed --exit-code 1 .
```

Para a imagem (precisa de Docker):

```powershell
docker build -t auth-service:local .
trivy image --severity CRITICAL --ignore-unfixed --exit-code 1 auth-service:local
```

### gosec (Go)

```powershell
winget install GoLang.Go
go install github.com/securego/gosec/v2/cmd/gosec@v2.30.0
& "$(go env GOPATH)\bin\gosec.exe" -severity high ./...
```

No `evaluation-service`, o CI usa também `-exclude=G703,G704` (ver seção 6):

```powershell
& "$(go env GOPATH)\bin\gosec.exe" -severity high -exclude=G703,G704 ./...
```

### bandit (Python)

```powershell
winget install Python.Python.3.12
python -m pip install bandit==1.9.4
python -m bandit -r . -lll -x ./test_app.py
```

Se criar um ambiente virtual (`python -m venv .venv`), exclua-o com `-x ./test_app.py,./.venv`.

## 5. Como ler a saída

**Trivy** mostra uma tabela com: biblioteca, ID da CVE, severidade, versão instalada, versão corrigida e título. Ação: atualize a biblioteca para a "versão corrigida".

Exemplo real deste projeto: `golang.org/x/crypto v0.20.0`, CVE-2024-45337, corrigida em `v0.31.0`. A correção foi:

```powershell
go get golang.org/x/crypto@v0.31.0
go mod tidy
```

**gosec** mostra, por achado, a regra (`[G704]`), a severidade e confiança (`Severity: HIGH Confidence: MEDIUM`), o arquivo e a linha, e o trecho de código. Leia a descrição da regra no repositório do gosec para entender o risco.

**bandit** mostra `Issue: [B602:...]`, `Severity`, `Confidence`, `Location` (arquivo:linha) e um link com a explicação.

## 6. Tratar falso positivo

Passos:

1. Entenda a regra e siga o caminho dos dados: o valor que dispara o alerta vem de um usuário ou de configuração controlada por você?
2. Se for risco real, corrija o código.
3. Se for falso positivo, registre a justificativa e silencie **apenas aquela regra**, no menor escopo possível, com comentário em português.

Formas de silenciar:

- gosec, no código: comentário `// #nosec G704 -- justificativa`; ou na linha de comando: `-exclude=G704`.
- bandit, no código: comentário `# nosec B602 - justificativa` na mesma linha.
- Trivy: arquivo `.trivyignore` com o ID da CVE (use só se não houver correção e com justificativa).

### Exclusões que existem hoje

No `ci-evaluation.yml` o gosec roda com `-severity high -exclude=G703,G704` (decisão do usuário). O gosec 2.30.0 acusava 4 vezes `G704` (SSRF por taint) em `evaluator.go` (`fetchFlag`, `fetchRule`) e 1 vez `G703` (path traversal) em `main.go:60` (`os.ReadFile` de `SERVICE_API_KEY_FILE`). A análise concluiu que são falsos positivos ou risco aceito:

- O host das requisições vem das variáveis `FLAG_SERVICE_URL` e `TARGETING_SERVICE_URL`, definidas no deployment, e não do usuário.
- O caminho de `SERVICE_API_KEY_FILE` também vem do ambiente do deployment.
- O `flag_name` informado pelo usuário só entra no trecho do caminho da URL interna.

O `auth-service` roda o gosec sem nenhuma exclusão (0 achados). O ideal, no futuro, é validar o `flag_name` e remover as exclusões.

## 7. Resultado da verificação local (desenvolvimento)

Com Trivy 0.77.0, gosec 2.30.0 e bandit 1.9.4: Trivy `fs` com 0 achados CRITICAL nos 5 serviços, bandit `-lll` com 0 achados nos 3 serviços Python, gosec com 0 achados no auth e 0 no evaluation (com as exclusões acima). O Trivy da imagem Docker e o push no ECR **não foram verificados localmente** (sem Docker); rodam no GitHub Actions.
