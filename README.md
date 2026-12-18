# Lacrei Saúde — Desafio Técnico DevOps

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

Windows PowerShell (sem mudar política de execução global):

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

Requer Docker Engine/Desktop ativo e Compose v2. Após `python scripts/init_env.py` (ou `py -3.13 scripts/init_env.py` no Windows):

```bash
docker compose up -d --build
docker compose ps
docker compose logs --tail 30 api
docker compose exec api id -u
curl -fsS http://127.0.0.1:8000/health
docker compose down
```

UID esperado: 10001. O Compose usa loopback, rootfs read-only, tmpfs, capacidades removidas e no-new-privileges. No Windows existe também `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\start.ps1` (bypass apenas nesse processo; revisar o script antes de executar). O script verifica Docker, cria a chave local se necessária, sobe a API e valida health. Não usar o Compose local como configuração pública de produção.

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
| Container | Multi-stage, base slim, usuário 10001, sem dependências de desenvolvimento, hardening Compose/CI. |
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

`infra/` inclui ECR imutável com scan, log group CloudWatch com retenção, tópico SNS e alarme 5xx opcional para ALB existente. Não provisiona ambiente completo, não tem assinatura SNS ativa e não foi aplicado. Consulte [infra/README.md](infra/README.md) para validar sem deploy. Recursos AWS podem gerar custos; nenhuma infraestrutura é necessária para a entrega.

## Registro de decisões, erros e próximos passos

| Registro | Decisão / situação |
|---|---|
| ADR-01 | Django 5.2 LTS e Python 3.13; API mínima sem banco ou Django REST Framework para evitar complexidade desnecessária. |
| ADR-02 | Gunicorn e Docker multi-stage; Compose somente local. |
| ADR-03 | CI sem segredos persistentes; publicação e deploy ficam condicionados a uma release futura e OIDC. |
| ADR-04 | Separação do health público e da sonda interna para resolver conflito de Host/SSL redirect do ALB, sem liberar wildcard. |
| ADR-05 | Terraform parcial e deploy AWS apenas documentado para evitar custo e reduzir risco. |
| Bloqueio observado na geração | O ambiente de geração possuía Python 3.13.5, mas pip não encontrou as distribuições solicitadas; Docker, Ruff e Terraform não estavam disponíveis. Por isso não foi possível executar testes Django, lint Ruff, build, smoke test ou validação Terraform aqui. Não se presume CI aprovada. |

Melhorias futuras: lock transitivo com hashes; pin de base por digest; scan de dependências/imagem e secrets no CI com política de severidade; SBOM e assinatura; workflow de CD e aprovação; Terraform completo com IAM/rede; SLO, alertas e teste sintético, testes de carga e rollback simulado. Validar atualizações de dependências periodicamente. Antes de uso real, revisar TLS ponta a ponta, logging e proteção de dados com o time de segurança.

## Uso de IA e Refatoração

ChatGPT foi utilizado para estruturar o repositório inicial, gerar exemplos de código, pipeline, Terraform e documentação. Não foram fornecidos secrets, tokens ou dados pessoais reais para a geração técnica. Durante a revisão do desenho foram identificados riscos de chaves estáticas, Host wildcard, acesso público à sonda interna, logs excessivos e imagens mutáveis: a solução passou a gerar chaves efêmeras, separar sondas, reduzir logs, fixar Actions por SHA e propor deploy por digest. Essas são refatorações do desenho assistido, não resultados de um teste executado. Limitações: a IA não conseguiu instalar dependências nem executar Docker/Terraform neste ambiente; ainda é necessária revisão humana e homologação. O candidato deve complementar este registro com os ajustes e evidências que realmente executar antes da submissão.

## Evidências de validação

Consulte [docs/validacao.md](docs/validacao.md). Após execução local e no GitHub Actions, registrar o commit, link da execução, resultados, falhas e correções reais. Não declarar checks aprovados sem evidência.

## Referências técnicas

- [Django 5.2 LTS](https://docs.djangoproject.com/en/5.2/releases/5.2/)
- [Django deployment checklist](https://docs.djangoproject.com/en/5.2/howto/deployment/checklist/)
- [GitHub Actions: secure use](https://docs.github.com/en/actions/reference/security/secure-use)
- [GitHub OIDC na AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws)
- [ECS deployment circuit breaker](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/deployment-circuit-breaker.html)
- [Ruff](https://docs.astral.sh/ruff/)

## Homologacao local atualizada

Consulte [evidencias da homologacao mais recente](docs/validacao-final.md). Os resultados anteriores no registro inicial refletem o ambiente de geracao; o relatorio atualizado informa a execucao local e as pendencias de CI e seguranca.
