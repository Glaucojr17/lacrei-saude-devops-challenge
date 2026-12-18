# Homologacao local - Lacrei Saude

Executado em 2026-12-18 00:23:13 -03:00. Evidencias produzidas pelo script de homologacao, em Windows com containers Linux. Nao equivale a aprovacao da CI remota.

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

## Seguranca e refatoracoes

- Na homologacao de 15/12/2026, Ruff, 8 testes Django, pip check e check --deploy passaram. O Host invalido foi rejeitado e o formatter de privacidade evitou o traceback. Um erro anterior do socket de controle Gunicorn motivou sua desativacao, preservando rootfs read-only.
- A varredura inicial Docker Scout de 15/12/2026 reportou 0 criticas e 12 altas (OpenSSL, glibc, Perl, msgpack, urllib3 e setuptools). O scan filtrava somente HIGH/CRITICAL.
- O script tenta atualizar pacotes Debian e retirar ferramentas Python de instalacao que nao sao necessarias em runtime. O novo resultado precisa ser analisado, inclusive CVEs sem versao corrigida. Nao se presume ausencia de vulnerabilidades. Scan atual: ACHADOS HIGH/CRITICAL; revisar e tratar antes da entrega.
- Imagem candidata: sha256:1c3e7b7f105bdb2eb4663472cc29544d23f4c7477764200623a4612410e12422.
- O teste de recuperacao, quando executado, usa uma imagem anterior local por ID em container descartavel, sem trocar o servico publico nem expor uma porta. Nao simula todos os aspectos de um rollback ECS.
- Terraform foi apenas formatado/inicializado/validado. Nenhum recurso AWS criado, nenhum plan/apply realizado. ECR, CloudWatch e SNS continuam sendo uma fundacao parcial proposta.
- ChatGPT auxiliou na geracao inicial, na analise das falhas e neste script; o candidato deve revisar as alteracoes, conferir resultados e justificar riscos residuais. Nenhum secret real foi incluido nesta evidencia.
- GitHub Actions, URL da execucao e SHA: preencher depois de publicar e verificar o pipeline.

Os logs brutos ficam localmente em .validation/ (ignorados no Git e Docker). Revisar os achados e registrar o aceite de risco antes de publicar.

## Nova avaliacao: imagem Alpine (20261218-003223)

- Motivo: a imagem Debian atualizada apresentou 2 CVEs criticas e 1 alta associadas ao pacote-fonte Perl (CVE-2026-151128, CVE-2026-151129 e CVE-2026-148636), sem versao corrigida indicada pelo Scout.
- Experimento: base Python 3.13.18 Alpine 3.25, atualizacao de pacotes, sem pip/setuptools/wheel no runtime. Alpine usa musl em vez de glibc; a compatibilidade precisa ser validada novamente. Nao removemos componentes essenciais do Debian.
- ID candidato: sha256:945cf06528f80a36318489d0664c5c2970a2f45d7d48b7cdc6148f88a1bcc3e5
- Testes Django e check de producao no candidato: APROVADO
- Health, UID e rootfs read-only: APROVADO
- Scout HIGH/CRITICAL: APROVADO no filtro HIGH/CRITICAL; nenhum achado reportado
- Promocao local da imagem candidata: True


O resultado representa a varredura realizada nesta data, nao garantia permanente de ausencia de CVEs. Sem deploy AWS, push ou envio de email.
