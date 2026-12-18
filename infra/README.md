# Terraform — fundação opcional

Este módulo é deliberadamente parcial: ECR imutável com scan no push, log group com retenção de 14 dias, tópico SNS e alarme ALB 5xx opcional. Não cria VPC, ALB, ECS, ACM, IAM, Secrets Manager nem assinatura SNS. A arquitetura completa e as permissões estão propostas em `../README.md` e `../docs/deploy-rollback.md`.

Validação sem credenciais (requer internet para baixar o provider):

```bash
terraform fmt -check -diff
terraform init -backend=false
terraform validate
```

Para o alarme, informe `alb_dimension` com o sufixo ARN de um ALB existente. Após provisionamento autorizado, configure uma assinatura SNS por console ou IaC, confirme-a e faça um teste de entrega com dados fictícios. A métrica 5xx não detecta ausência de tráfego ou indisponibilidade sozinha: adicionar `UnHealthyHostCount` e uma sonda externa.

Não foi aplicado e não é necessário aplicar para o desafio. Não há garantia de free tier: ECR, logs, alarmes, SNS e demais recursos podem gerar custos. Se houver aprovação futura, use backend remoto criptografado e acesso restrito, versionando `.terraform.lock.hcl` gerado; nunca versionar state, planos ou credenciais. Revisar `terraform plan` antes de qualquer `apply` e remover recursos após a demonstração, incluindo imagens ECR após confirmar que não são necessárias para rollback. Não execute `apply` apenas para validar este repositório.
