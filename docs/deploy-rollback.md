# Runbook proposto: deploy e rollback

**Status:** desenho de produção, sem conta AWS conectada, sem deploy executado. O workflow entregue é CI com imagem candidata local ao runner; publicação e CD são etapas futuras, condicionadas à aprovação.

## Pré-requisitos e acesso

- VPC em duas AZs; ALB público; tasks ECS Fargate em sub-redes privadas sem IP público. SG do ALB permite 443 público e 80 apenas para redirecionamento; SG das tasks aceita 8000 somente do SG do ALB. Egress para ECR, S3, Logs e Secrets Manager por endpoints privados ou NAT conforme arquitetura e orçamento. Nenhum SSH de entrada.
- Domínio e certificado ACM validado; listener TLS 1.2+ (preferir política moderna com TLS 1.3), HTTP 80 redireciona para 443. Listener HTTPS só encaminha o host autorizado e bloqueia `/_internal/health` com 404 antes da regra de encaminhamento. Target group faz HTTP GET `/_internal/health` diretamente na porta 8000; esse endpoint está isento de redirect e validação de Host por necessidade técnica do ALB, retorna somente status. Não expor a porta da task. O TLS termina no ALB nesta proposta; em produção com exigência de criptografia ponta a ponta, configurar target HTTPS com proxy/certificado e revisar a sonda. Para `SECURE_PROXY_SSL_HEADER`, assegurar que o ALB sobrescreva/sanitize X-Forwarded-Proto e que nenhuma origem não confiável alcance a task. Validar esse comportamento antes da publicação. HSTS de um ano incluindo subdomínios/preload exige aprovação sobre o domínio e validação prévia; não submeter ao preload automaticamente.
- GitHub Environment `production` com aprovação/restrição de branch quando disponível; permissões do workflow de deploy `contents: read`, `id-token: write` apenas nesse job. CI sem acesso AWS. GitHub OIDC: trust policy com `aud=sts.amazonaws.com` e `sub=repo:OWNER/REPO:environment:production` (ajustar ao formato efetivo do subject da conta). Sem access keys persistentes.
- Role de deploy: push somente ao ECR da API (`ecr:GetAuthorizationToken` exige `*`; operações de upload e PutImage limitadas ao ARN do repo); `ecs:UpdateService` limitado ao serviço alvo, `ecs:DescribeServices` e registro/consulta de task definition conforme escopo suportado; `iam:PassRole` somente nos ARNs das roles de execução e task, com `iam:PassedToService=ecs-tasks.amazonaws.com`. Sem acesso a valores do Secrets Manager. Revisar IAM Access Analyzer e CloudTrail.
- Role de execução ECS: leitura das imagens ECR, escrita apenas no log group do serviço, `secretsmanager:GetSecretValue` restrito ao ARN da chave Django; `kms:Decrypt` limitado à CMK se utilizada. Task role sem permissões AWS enquanto a API não consome serviços. Separar roles e ambientes; não usar AdministratorAccess.
- Secrets Manager: criar uma chave aleatória (não reutilizar a do laboratório), mapear como `DJANGO_SECRET_KEY` pela propriedade `secrets` da task definition. Não imprimir nem armazenar em arquivos, Docker ARG, outputs ou state Terraform. Rotação: publicar nova versão do secret e substituir tasks; se houver sessões/assinaturas, planejar compatibilidade e revogação. `APP_ENV=production`, `DJANGO_ALLOWED_HOSTS=api.seudominio.example`. `AWS_ROLE_ARN`, região e nomes de recursos podem ser GitHub Variables, pois não são segredos. Se houver credencial de terceiro, usar GitHub Environment Secrets restritos ao job autorizado; não disponibilizar em PRs.

## Release e deploy

1. Proteger `main`: PR, revisão, checks de lint/testes/build obrigatórios; bloquear force push. Revisar dependências e imagem, executar scanner de vulnerabilidades com política de exceções e registrar resultados. Habilitar secret scanning/push protection quando disponível.
2. Em um workflow futuro acionado somente por release aprovada, repetir as validações da CI no mesmo commit ou promover o artefato já validado e assinado. Assumir a role via OIDC, autenticar ECR e publicar imagem com tag do SHA completo (imutável). Registrar digest `sha256:...` retornado pelo ECR, versão da task definition e commit. Nunca usar `latest` para deploy. O CI atual não publica a imagem e ela é descartada ao fim do runner.
3. Registrar uma nova task definition com URI `REPO@sha256:DIGEST`, 2 tasks em AZs distintas, CPU/memória dimensionadas, non-root 10001, root filesystem somente leitura se homologado e volume temporário gravável para `/tmp`, sem modo privilegiado, logs `awslogs`. Configurar health check do container e do target group. Habilitar ECS rolling update (minimumHealthyPercent=100, maximumPercent=200), deployment circuit breaker com rollback; ajustar capacidade e limites.
4. Atualizar serviço, aguardar estabilidade, conferir versão/digest, target health, logs e métricas. Testar HTTPS `/health` (200 e JSON esperado), redirect de HTTP e bloqueio do endpoint interno no listener. Verificar métricas e alarmes antes de liberar. Acompanhar janela inicial (ex.: 15 minutos) e registrar evidências sem dados pessoais.

## Rollback seguro — revisão anterior imutável

Gatilhos propostos: falha de health checks, alarme de 5xx (5 erros/min por dois minutos), degradação importante de latência ou incidente de segurança. O circuito de ECS pode voltar automaticamente ao último deployment COMPLETED quando a nova versão falha; para regressões após estabilidade, rollback manual.

1. Interromper promoção e notificar time. Identificar última revisão saudável e digest em registro de releases. Verificar que a imagem ainda está no ECR e compatível com configuração e segredos atuais. Preservar logs e evidências; não registrar payloads.
2. Com CLI autenticada em role operacional autorizada, substituir as variáveis por nomes e revisão reais (exemplo ilustrativo):

```bash
aws ecs update-service --cluster "$CLUSTER" --service "$SERVICE" \
  --task-definition "$PREVIOUS_TASK_DEFINITION_ARN"
aws ecs wait services-stable --cluster "$CLUSTER" --services "$SERVICE"
aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE"
curl --fail --silent --show-error "https://$API_HOST/health"
```

3. Confirmar task definition e digest efetivamente em execução (não somente `services-stable`), target health e redução dos erros/latência. Registrar incidente e comunicar recuperação. Se não recuperar, escalar para responsável e manter tráfego na última versão saudável quando viável.
4. Corrigir em nova branch, abrir PR e repetir pipeline; não sobrescrever tag ou mascarar a falha com deploy sem testes. A API atual não tem banco. Quando houver banco, usar migrations compatíveis (expand/contract), backup verificado e plano separado para restauração, evitando rollback destrutivo automático.

## Observabilidade e privacidade

Gunicorn envia access logs a stdout e erros a stderr; formato reduzido a método/status/duração em microssegundos. Logs Django omitem conteúdo de mensagens de request/security. Não registrar IP, URLs, query strings, cookies, credenciais, tokens, prontuários ou payloads. Revisar logs de erro de futuras funcionalidades (stack traces podem conter dados), acesso a logs com IAM, retenção conforme política, criptografia e auditoria. Logs do CI ficam em Actions; não imprimir secrets ou `docker inspect` completo. CloudWatch: métrica ALB 5xx, UnHealthyHostCount, TargetResponseTime p95, CPU/memória ECS, e teste sintético HTTPS. SNS com assinatura confirmada em canal autorizado, alerta sem PII, runbook e responsável. SLO inicial proposto 99,9% de disponibilidade mensal; não medido neste laboratório. Configurar budgets/alertas antes de provisionar; budgets não são limites rígidos de gasto.
