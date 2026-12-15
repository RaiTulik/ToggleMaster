# Testes dos serviços

Os testes são mínimos e não precisam de banco, Redis, SQS nem AWS. O CI roda os mesmos comandos no job `build-test` de cada workflow.

## Pré-requisitos

- Go (o CI usa 1.26) para `auth-service` e `evaluation-service`.
- Python 3.12 para `flag-service`, `targeting-service` e `analytics-service`.

## Serviços Go

Em `auth-service` e em `evaluation-service`:

```powershell
go build ./...
go vet ./...
go test ./...
```

No Windows, `go build ./...` pode gerar um `.exe` na pasta do serviço; apague-o depois, pois não deve ir ao Git.

## Serviços Python

Em `flag-service`, `targeting-service` e `analytics-service`:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt pytest
.\.venv\Scripts\python.exe -m pytest -q
```

A pasta `.venv` já está no `.gitignore`. Lint opcional (o CI usa `flake8==7.5.0`, configurado em `.flake8` de cada serviço):

```powershell
.\.venv\Scripts\python.exe -m pip install flake8
.\.venv\Scripts\python.exe -m flake8
```

Para Go, o lint do CI é o `golangci-lint` (configuração em `.golangci.yml` nos dois serviços Go).

## O que os testes cobrem

### `auth-service/auth_test.go` (6 testes, pacote `main`, sem banco)

- `generateAPIKey`: valor não vazio e diferente a cada chamada.
- `hashAPIKey`: 64 caracteres hexadecimais e resultado determinístico.
- `bearerKey`: extração da chave do cabeçalho `Authorization: Bearer`.
- `healthHandler`: 200 em `GET` e 405 em `POST`.
- `validateKeyHandler`: sem Bearer devolve 401, antes de consultar o banco.
- `masterKeyAuthMiddleware`: 403 sem chave ou com chave errada; repassa a requisição com a chave certa.

### `flag-service/test_app.py` (4 testes) e `targeting-service/test_app.py` (5 testes)

Usam `unittest` com `DATABASE_URL` e `AUTH_SERVICE_URL` fictícias definidas antes do `import app` (o módulo encerra se faltarem) e `requests.get` simulado. Cobrem: `/health` com 200, rota protegida sem `Authorization` com 401, resposta 401 do auth repassada como 401 e `POST` com corpo inválido com 400, sem tocar no banco.

### Testes já existentes

- `evaluation-service/handlers_test.go` e `sqs_test.go` (Go, com miniredis).
- `analytics-service/test_app.py` (4 testes).

## O que não é coberto

Integração com PostgreSQL, Redis, SQS e DynamoDB reais. Isso é validado manualmente no ambiente local (Compose) e na AWS (ver `docs/fase3/README.md`, seção 10).

## Resultado da verificação local (desenvolvimento)

`go build`, `go vet` e `go test` passaram em auth e evaluation. `pytest` passou em flag (4), targeting (5) e analytics (4). `flake8` com 0 erros nos 3 serviços Python e `golangci-lint` com 0 issues nos 2 Go.
