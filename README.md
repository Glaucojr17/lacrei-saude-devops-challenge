# Lacrei Saúde — Desafio Técnico DevOps

[![DevSecOps CI](https://github.com/Glaucojr17/lacrei-saude-devops-challenge/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Glaucojr17/lacrei-saude-devops-challenge/actions/workflows/ci.yml)

API Django fictícia e stateless, pipeline de integração contínua e proposta de entrega segura. Projeto independente para o processo seletivo de voluntariado; não é um sistema oficial da Lacrei Saúde e não utiliza dados de pacientes.

## Objetivo

Entregar uma API mínima com segurança desde o desenvolvimento, automação reproduzível, logs úteis sem dados pessoais e documentação de deploy e recuperação. Python 3.13, Django 5.2 LTS, Gunicorn, pip, Ruff, Docker e GitHub Actions. O deploy AWS é opcional e **não foi realizado**. A infraestrutura Terraform é uma fundação parcial, não uma implantação completa.

## Executar localmente (Python 3.13)

Linux/macOS:

```bash
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements-dev.txt
python scripts/init_env.py
set -a; source .env; set +a
python -m ruff check .
python manage.py check
python manage.py test --verbosity 2
python manage.py runserver 127.0.0.1:8000
```

Windows PowerShell (sem mudar a política de execução global):

```powershell
py -3.13 -m venv .venv
$python = '.\.venv\Scripts\python.exe'
& $python -m pip install -r requirements-dev.txt
& $python scripts/init_env.py
Get-Content .env | ForEach-Object {
    $name, $value = $_ -split '=', 2
    [Environment]::SetEnvironmentVariable($name, $value, 'Process')
}
& $python -m ruff check .
& $python manage.py check
& $python manage.py test --verbosity 2
& $python manage.py runserver 127.0.0.1:8000
```

O script cria `.env` uma única vez, com chave aleatória, sem sobrescrever arquivo existente. O `.env.example` contém apenas placeholders. O Django exige chave válida mesmo localmente. Não compartilhar `.env`. O `runserver` serve somente para desenvolvimento, nunca produção.

Teste em outro terminal ou navegador:

```bash
curl -fsS http://127.0.0.1:8000/health
```

Resposta esperada: `{"status": "ok"}` (HTTP 200). HEAD permitido; POST retorna 405; outras rotas retornam 404. Health não acessa banco; não expõe versões ou dados sensíveis.

## Executar com Docker

Requer Docker Engine/Desktop ativo e o plugin Docker Compose (`docker compose`). No Windows, o script `scripts/start.ps1` cria o `.env` e inicia a aplicação sem exigir Python instalado no host:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start.ps1
Invoke-RestMethod http://127.0.0.1:8000/health
```

Em Linux/macOS, após `python scripts/init_env.py` (ou `python3.13 scripts/init_env.py`, conforme a instalação), use os comandos abaixo. Eles também funcionam no Windows após a criação do `.env`; para a chamada HTTP no PowerShell, use `Invoke-RestMethod` ou `curl.exe`.

```bash
docker compose up -d --build
docker compose ps
docker compose logs --tail 30 api
docker compose exec api id -u
curl -fsS http://127.0.0.1:8000/health
docker compose down
```

UID esperado: 10001. O Compose usa loopback, rootfs read-only, tmpfs, capacidades removidas e no-new-privileges. O bypass no comando PowerShell vale apenas para aquele processo; revise o script antes de executá-lo. O script verifica Docker, sobe a API e valida health. Não usar o Compose local como configuração pública de produção.

## CI/CD

```mermaid
flowchart LR
    A[Push ou PR para main] --> B[Ruff e pip check]
    B --> C[Testes Django e check deploy]
    C --> D[Docker build por SHA]
    D --> E[Smoke test e hardening]
    E --> F[CI aprovada]
    F -. Futuro / aprovação .-> G[ECR por digest]
    G -.-> H[ECS Fargate]
    H -.-> I[CloudWatch / SNS]
```

O workflow `DevSecOps CI` é acionado por push/PR para main ou manualmente. O job build depende de quality. Executa Ruff, testes Django, `pip check`, check de produção, build e smoke test HTTP, Docker health, UID e rootfs read-only. Logs e limpeza são executados mesmo em falha. Cada job tem timeout; execuções obsoletas são canceladas. Actions fixadas por commit SHA, `contents: read` e checkout sem persistir credencial. Não usa `pull_request_target`, chaves AWS nem secrets reais em código de PR; gera chave aleatória efêmera e mascara o valor. Dependabot acompanha pip, Docker, Actions e Terraform. As dependências diretas são fixadas, mas não há lock completo de transitivas/hashes nem pin de digest da imagem base: próximos passos de reprodutibilidade e segurança.

**Entrega:** o job de build produz uma imagem no runner e a valida, mas não a publica. O CD está arquitetado, não ativo. Para promover a mesma versão no futuro, publicar artefato verificado ou repetir a validação no mesmo commit em workflow de release aprovado, registrando o digest imutável e adicionando assinatura/SBOM.

## Segurança e LGPD

| Controle | Implementação / estratégia |
|---|---|
| Segredos | `.env` e chaves ignorados no Git/Docker; chave obrigatória e efêmera na CI; AWS Secrets Manager para produção. GitHub Environment Secrets quando credencial externa for necessária. |
| CORS | Sem middleware CORS e sem `Access-Control-Allow-Origin`: não há frontend cross-origin. CORS é política do navegador, não autenticação; se necessário usar allowlist de origens HTTPS, sem wildcard com credenciais, CSRF e autenticação separadas. |
| HTTPS | HTTP somente laboratório e sonda interna; ACM/ALB HTTPS, redirect, HSTS, proxy confiável e cookies seguros em produção. Não há TLS real provisionado. |
| Acesso | CI somente leitura; OIDC e IAM por recurso/role; tasks privadas, SG restritivo; sem SSH. |
| Container | Multi-stage, base Python 3.13 Alpine, sem ferramentas de instalação no runtime, usuário 10001, sem dependências de desenvolvimento, hardening Compose/CI. |
| Django | DEBUG=False, hosts explícitos, validação de Host, headers de segurança, `never_cache`; health interno sem dados. |
| Logs | stdout/stderr; sem payload, query, IP, credenciais; logs CI acessíveis pelo GitHub. Revisar exceções e retenção em produção. |
| Dados | API fictícia sem banco, sem PII, sem informações clínicas. Não inserir dados reais em prompts ou evidências. |

A sonda privada `/_internal/health` permite o Host com IP privado usado pelo ALB, diferentemente do endpoint público. Deve ser bloqueada no listener público. A exposição direta do container invalida as premissas de proxy/TLS; revisar segurança de rede antes de qualquer deploy.

## Deploy proposto e rollback

```mermaid
flowchart TD
    U[Usuário HTTPS] --> A[ALB + ACM]
    A --> E[ECS Fargate privado]
    R[ECR imagem por digest] --> E
    S[Secrets Manager] --> E
    E --> L[CloudWatch Logs e métricas]
    L --> N[SNS alertas]
    G[GitHub release aprovada / OIDC] --> R
    G --> E
```

A arquitetura usa AWS ECS Fargate em sub-redes privadas, ALB com HTTPS e certificados ACM, ECR com tags imutáveis, Secrets Manager e IAM/OIDC. O deploy faria rolling update com health checks e circuit breaker. Rollback: retornar à última task definition e digest saudáveis, aguardar estabilidade, conferir health e métricas, documentar o incidente e corrigir via novo PR. Não reutilizar `latest`. Para detalhes de rede, IAM, TLS, comandos e critérios de rollback, consulte [runbook de deploy e rollback](docs/deploy-rollback.md).

### Terraform e alertas (diferencial)

`infra/` inclui ECR imutável com scan, log group CloudWatch com retenção, tópico SNS e alarme 5xx opcional para ALB existente. Não provisiona ambiente completo, não tem assinatura SNS ativa e não foi aplicado. Consulte [infra/README.md](infra/README.md) para validar sem deploy. Recursos AWS podem gerar custos; não é necessário provisioná-los para este desafio.

## Registro de decisões, erros e próximos passos

| Registro | Decisão / situação |
|---|---|
| ADR-01 | Django 5.2 LTS e Python 3.13; API mínima sem banco ou Django REST Framework para evitar complexidade desnecessária. |
| ADR-02 | Gunicorn e Docker multi-stage; Compose somente local. |
| ADR-03 | CI sem segredos persistentes; publicação e deploy ficam condicionados a uma release futura e OIDC. |
| ADR-04 | Separação do health público e da sonda interna para resolver conflito de Host/SSL redirect do ALB, sem liberar wildcard. |
| ADR-05 | Terraform parcial e deploy AWS apenas documentado para evitar custo e reduzir risco. |
| Erros de homologação | Indisponibilidade inicial do Docker Desktop e ausência de Python 3.13 no Windows, resolvidas com o Docker ativo e os testes em container. O socket de controle do Gunicorn gerava erro com rootfs somente leitura; foi desativado. A imagem Debian ainda apresentava achados HIGH/CRITICAL após ajustes, motivando a migração para Alpine. |

Melhorias futuras: lock transitivo com hashes; pin de base por digest; scan de dependências/imagem e secrets no CI com política de severidade; SBOM e assinatura; workflow de CD e aprovação; Terraform completo com IAM/rede; SLO, alertas e teste sintético, testes de carga e exercício de rollback em ECS (a recuperação local de uma imagem anterior já foi testada).

## Uso de IA e Refatoração

Utilizei o ChatGPT como ferramenta de apoio na estruturação inicial do projeto, na elaboração de trechos de código e scripts, na revisão das boas práticas e na investigação de problemas. As sugestões passaram por homologação no meu ambiente Windows/Docker e pelo GitHub Actions. A geração inicial não permitia executar todas as ferramentas; nos testes reais, ajustei o Gunicorn para funcionar com o filesystem somente leitura, refinei os logs e substituí a imagem Debian por Alpine após a análise de vulnerabilidades. Os resultados estão registrados nas evidências de validação. Não utilizei segredos, tokens ou dados reais de pacientes nos prompts de implementação; os exemplos são fictícios.

## Evidências de validação

Consulte o [relatório consolidado de homologação](docs/validacao-final.md) e a [execução aprovada do GitHub Actions](https://github.com/Glaucojr17/lacrei-saude-devops-challenge/actions/runs/50220389650), referente ao commit de código `7974dda`. O [registro inicial](docs/validacao.md) preserva o contexto histórico e as limitações do ambiente de geração; as pendências daquela etapa foram superadas conforme o relatório final. A [CI do commit de revisão da documentação](https://github.com/Glaucojr17/lacrei-saude-devops-challenge/actions/runs/50373262748) também foi aprovada.

Os scripts `Finalizar-Lacrei.ps1` e `Ajuste-Alpine-Lacrei.ps1` preservam a automação utilizada na homologação histórica. Não são necessários para iniciar a versão final e podem alterar arquivos, imagens e relatórios locais; para uso normal, prefira `scripts/start.ps1` ou os comandos Docker acima.

## Referências técnicas

- [Django 5.2 LTS](https://docs.djangoproject.com/en/5.2/releases/5.2/)
- [Django deployment checklist](https://docs.djangoproject.com/en/5.2/howto/deployment/checklist/)
- [GitHub Actions: secure use](https://docs.github.com/en/actions/reference/security/secure-use)
- [GitHub OIDC na AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws)
- [ECS deployment circuit breaker](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/deployment-circuit-breaker.html)
- [Ruff](https://docs.astral.sh/ruff/)

## Resultado da entrega

- 8 testes Django aprovados, Ruff e check de produção aprovados.
- Imagem Alpine de 28 MB, contra 56 MB da imagem original, conforme Docker Scout.
- Nenhum achado HIGH/CRITICAL na varredura local da imagem candidata em 18/12/2026. O resultado é pontual, não equivale a ausência de toda vulnerabilidade e não é um gate automatizado da CI.
- Health, usuário não-root, filesystem somente leitura, logs e recuperação local da imagem anterior verificados.
- Terraform formatado, inicializado e validado, sem executar `plan` ou `apply`.
- CI remota: lint/testes e build/smoke test aprovados.
- Deploy na AWS opcional não realizado por decisão consciente de economia e redução de risco; não foram criados recursos na nuvem. A proposta de deploy e rollback permanece documentada.
