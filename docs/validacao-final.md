# Homologação final — Lacrei Saúde

Executado em 2026-12-18 00:23:13 -03:00. Evidencias produzidas pelo script de homologacao, em Windows com containers Linux. Registro histórico da primeira execução local; os resultados finais e a CI remota constam nas seções seguintes.

| Verificacao | Resultado |
|---|---|
| Docker Engine | APROVADO |
| Ajuste de seguranca do Dockerfile | APLICADO; requer novo scan |
| Ruff, testes, pip check e configuracao de producao | APROVADO |
| Docker build | APROVADO |
| HTTP health, Docker healthy, UID 10001, rootfs read-only | APROVADO |
| Logs via Docker Compose | DISPONIVEIS; revisar erros |
| Docker Scout HIGH/CRITICAL | ACHADOS HIGH/CRITICAL; revisar e tratar antes da entrega |
| Terraform fmt, init e validate (sem deploy) | APROVADO |
| Recuperacao local isolada da imagem anterior | APROVADO |
| Protecao .env no Git | APROVADO; revisar staging e historico antes do push |

## Segurança e refatorações — histórico da etapa Debian

- Na homologacao de 15/12/2026, Ruff, 8 testes Django, pip check e check --deploy passaram. O Host invalido foi rejeitado e o formatter de privacidade evitou o traceback. Um erro anterior do socket de controle Gunicorn motivou sua desativacao, preservando rootfs read-only.
- A varredura inicial Docker Scout de 15/12/2026 reportou 0 criticas e 12 altas (OpenSSL, glibc, Perl, msgpack, urllib3 e setuptools). O scan filtrava somente HIGH/CRITICAL.
- O script tenta atualizar pacotes Debian e retirar ferramentas Python de instalacao que nao sao necessarias em runtime. O novo resultado precisa ser analisado, inclusive CVEs sem versao corrigida. Nao se presume ausencia de vulnerabilidades. Resultado da etapa Debian: 2 achados críticos e 1 alto, tratados na etapa Alpine descrita abaixo.
- Imagem candidata: sha256:1c3e7b7f105bdb2eb4663472cc29544d23f4c7477764200623a4612410e12422.
- O teste de recuperacao, quando executado, usa uma imagem anterior local por ID em container descartavel, sem trocar o servico publico nem expor uma porta. Nao simula todos os aspectos de um rollback ECS.
- Terraform foi apenas formatado/inicializado/validado. Nenhum recurso AWS criado, nenhum plan/apply realizado. ECR, CloudWatch e SNS continuam sendo uma fundacao parcial proposta.
- ChatGPT auxiliou na geracao inicial, na analise das falhas e neste script; o candidato deve revisar as alteracoes, conferir resultados e justificar riscos residuais. Nenhum secret real foi incluido nesta evidencia.
- CI remota confirmada na seção de validação GitHub Actions ao final.

Os logs brutos ficam localmente em .validation/ (ignorados no Git e Docker). Os achados históricos foram reavaliados na etapa Alpine; novos scans devem ser executados periodicamente.

## Nova avaliacao: imagem Alpine (20261218-003223)

- Motivo: a imagem Debian atualizada apresentou 2 CVEs criticas e 1 alta associadas ao pacote-fonte Perl (CVE-2026-151128, CVE-2026-151129 e CVE-2026-148636), sem versao corrigida indicada pelo Scout.
- Experimento: base Python 3.13.18 Alpine 3.25, atualizacao de pacotes, sem pip/setuptools/wheel no runtime. Alpine usa musl em vez de glibc; a compatibilidade precisa ser validada novamente. Nao removemos componentes essenciais do Debian.
- ID candidato: sha256:945cf06528f80a36318489d0664c5c2970a2f45d7d48b7cdc6148f88a1bcc3e5
- Testes Django e check de producao no candidato: APROVADO
- Health, UID e rootfs read-only: APROVADO
- Scout HIGH/CRITICAL: APROVADO no filtro HIGH/CRITICAL; nenhum achado reportado
- Promocao local da imagem candidata: True


O resultado representa a varredura de HIGH/CRITICAL realizada naquela data, não garantia permanente de ausência de CVEs. O deploy AWS não foi realizado.


## Consolidação final — 18/12/2026

| Controle | Resultado observado |
|---|---|
| Ruff, Django tests e check --deploy | Aprovados |
| Testes Django no runtime Alpine | 8/8 aprovados |
| Build, health HTTP 200, Docker healthy | Aprovados |
| Usuário non-root (UID 10001) e rootfs read-only | Aprovados |
| Docker Scout 1.28.0 (filtro HIGH/CRITICAL) | 0 críticas e 0 altas reportadas na imagem Alpine |
| Tamanho e pacotes indexados | 28 MB e 42 pacotes, contra 56 MB e 149 pacotes na imagem inicial |
| Terraform fmt, init e validate | Aprovados (sem provisionamento AWS) |
| Recuperação local isolada de imagem anterior | Aprovada; não houve rollback real em ECS |

## GitHub Actions — evidência remota

- Workflow: DevSecOps CI, execução nº 1, disparada por push em main.
- Commit de código validado: [7974ddaae5d726724c77356a4b1a1294d4ca6f16](https://github.com/Glaucojr17/lacrei-saude-devops-challenge/commit/7974ddaae5d726724c77356a4b1a1294d4ca6f16).
- [Execução aprovada](https://github.com/Glaucojr17/lacrei-saude-devops-challenge/actions/runs/50220389650).
- Job Lint and tests: success (Ruff, testes e configuração de produção).
- Job Docker build and smoke test: success (build, health e hardening de runtime, logs e limpeza).

## Decisão de entrega

Deploy AWS opcional deliberadamente não executado, para preservar os recursos financeiros e reduzir riscos de provisionamento desnecessário. O Terraform é uma fundação parcial validada; a arquitetura, IAM/OIDC, HTTPS/TLS, observabilidade e rollback de produção estão documentados, sem alegar implementação em nuvem. A varredura Scout foi local, não constitui um gate de vulnerabilidades na CI.
