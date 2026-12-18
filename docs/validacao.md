# Evidências de validação — 14/12/2026

## Resultado no ambiente de geração

| Verificação | Resultado |
|---|---|
| Python 3.13.5, análise de sintaxe via `ast.parse` | 11 arquivos Python analisados com sucesso |
| Parsing YAML (PyYAML BaseLoader) | 3 arquivos válidos sintaticamente: Compose, CI, Dependabot |
| Parsing TOML (`tomllib`) | Configuração Ruff válida sintaticamente |
| Inspeção estática do workflow | build depende de quality; contents: read; referências Actions com 40 caracteres hexadecimais |
| Git ignore (repo temporário) | .env, .env.production, test.pem, terraform.tfstate ignorados; .env.example permitido |
| Gerador local de ambiente (cópia temporária) | cria chave sem imprimi-la, preserva arquivo em segunda execução; permissão 0600 no Linux |
| Instalação das dependências | Bloqueada: pip retornou `No matching distribution found for Django==5.2.20` no ambiente de geração; a versão existe no PyPI. Não foi possível concluir instalação aqui. |
| Ruff, Django tests, check --deploy | Pendente — dependências indisponíveis |
| Docker build, smoke test e execução | Pendente — Docker indisponível no ambiente de geração |
| Terraform fmt/init/validate | Pendente — Terraform indisponível no ambiente de geração |
| GitHub Actions | Pendente — repositório ainda não publicado |
| Deploy e rollback AWS | Não executados; propostas documentadas |

Os checks estáticos não substituem execução do pipeline. Nenhuma aprovação de runtime foi presumida. Nenhum segredo real foi armazenado no ZIP.

## Homologação pelo candidato

- [ ] Instalar Python 3.13 e dependências; executar Ruff e testes.
- [ ] Executar `docker compose up -d --build`; confirmar health, UID e logs; executar `docker compose down`.
- [ ] Executar Terraform fmt, init sem backend e validate (sem apply).
- [ ] Revisar todos os arquivos, especialmente configurações de segurança e documentação; confirmar que o Git não inclui `.env`.
- [ ] Publicar repositório independente e público; confirmar execução CI aprovada no GitHub Actions.
- [ ] Teste negativo opcional: em branch temporária, alterar um teste para falhar; conferir que build é ignorado; corrigir e conferir CI verde. Não deixar falha em main.
- [ ] Registrar URL da execução, SHA, data, comandos, resultados e ajustes reais na tabela abaixo. Não compartilhar prints contendo secrets ou informações pessoais.
- [ ] Revisar o relato de uso de IA e inserir apenas refatorações realmente feitas pelo candidato.

| Data | Commit / URL da execução | Etapa | Resultado e correção (preencher após executar) |
|---|---|---|---|
| — | — | Homologação local | Pendente |
| — | — | GitHub Actions | Pendente |
| — | — | Terraform | Pendente |
