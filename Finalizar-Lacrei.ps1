# Finaliza a homologacao local sem instalar Python/Terraform no Windows.
# Rode na raiz do projeto. Nao faz push, deploy AWS, terraform plan/apply ou limpeza global.
[CmdletBinding()]
param([switch]$SkipRemediation)
$ErrorActionPreference = 'Stop'
$root = (Get-Location).Path
if (-not (Test-Path (Join-Path $root 'manage.py')) -and (Test-Path (Join-Path $PSScriptRoot 'manage.py'))) {
    Set-Location $PSScriptRoot
    $root = (Get-Location).Path
}
foreach ($f in @('manage.py','Dockerfile','compose.yaml','requirements-dev.txt','config/settings.py','infra/main.tf','.github/workflows/ci.yml')) {
    if (-not (Test-Path (Join-Path $root $f))) { throw "Execute na raiz do projeto Lacrei: arquivo ausente $f" }
}
$utf8 = New-Object System.Text.UTF8Encoding($false)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$work = Join-Path $root '.validation'
New-Item -ItemType Directory -Force $work | Out-Null
$report = Join-Path $root 'docs/validacao-final.md'
$log = Join-Path $work "homologacao-$stamp.log"
$results = New-Object 'System.Collections.Generic.List[string]'
$requiredOk = $true
$baseline = $null
$scanStatus = 'PENDENTE'
$scanFile = Join-Path $work "scout-$stamp.log"
$script:finalImageId = ''

function Write-Utf8([string]$path, [string]$content) {
    [IO.File]::WriteAllText($path, $content, $utf8)
}
function Add-Ignore([string]$path, [string]$entry) {
    $s = [IO.File]::ReadAllText($path)
    if (($s -split '\r?\n') -notcontains $entry) {
        Write-Utf8 $path ($s.TrimEnd() + "`n" + $entry + "`n")
    }
}
function Record([string]$name,[string]$state) {
    $results.Add("| $name | $state |")
    Write-Host "[$state] $name" -ForegroundColor $(if ($state -eq 'APROVADO') {'Green'} else {'Yellow'})
}
function Run-Logged([string]$name,[string]$exe,[string[]]$toolArgs,[switch]$AllowFailure) {
    Write-Host "`n=== $name ===" -ForegroundColor Cyan
    Add-Content -LiteralPath $log -Value "`n=== $name ==="
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $exe @toolArgs 2>&1 | ForEach-Object {
            $line = $_.ToString()
            Write-Host $line
            Add-Content -LiteralPath $log -Value $line
        }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    if (-not $AllowFailure -and $code -ne 0) { throw "$name falhou (exit $code). Veja o log local." }
    return [int]$code
}
function Wait-HostHealth([string]$url) {
    for ($i=0; $i -lt 45; $i++) {
        try {
            $r = Invoke-RestMethod -Uri $url -TimeoutSec 3
            if ($r.status -eq 'ok') { return }
        } catch {}
        Start-Sleep -Seconds 2
    }
    throw "Health check nao respondeu em $url"
}
function Ensure-Docker {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & docker info --format '{{.ServerVersion}}' 2>$null | Out-Null; $ready = ($LASTEXITCODE -eq 0) }
    finally { $ErrorActionPreference = $previous }
    if (-not $ready) {
        $desktop = Join-Path $env:ProgramFiles 'Docker/Docker/Docker Desktop.exe'
        if (-not (Test-Path $desktop)) { throw 'Docker Desktop nao encontrado; inicie o Engine manualmente.' }
        Start-Process $desktop
        Write-Host 'Aguardando Docker Desktop...'
        for ($i=0; $i -lt 60; $i++) {
            Start-Sleep -Seconds 3
            $previous = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try { & docker info --format '{{.ServerVersion}}' 2>$null | Out-Null; $ready = ($LASTEXITCODE -eq 0) }
            finally { $ErrorActionPreference = $previous }
            if ($ready) { break }
        }
    }
    if (-not $ready) { throw 'Docker Engine indisponivel. Abra o Docker Desktop e tente novamente.' }
}
function Save-Report {
    $rows = $results -join "`n"
    $now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'
    $body = @"
# Homologacao local - Lacrei Saude

Executado em $now. Evidencias produzidas pelo script de homologacao, em Windows com containers Linux. Nao equivale a aprovacao da CI remota.

| Verificacao | Resultado |
|---|---|
$rows

## Seguranca e refatoracoes

- Na homologacao de 15/12/2026, Ruff, 8 testes Django, pip check e check --deploy passaram. O Host invalido foi rejeitado e o formatter de privacidade evitou o traceback. Um erro anterior do socket de controle Gunicorn motivou sua desativacao, preservando rootfs read-only.
- A varredura inicial Docker Scout de 15/12/2026 reportou 0 criticas e 12 altas (OpenSSL, glibc, Perl, msgpack, urllib3 e setuptools). O scan filtrava somente HIGH/CRITICAL.
- O script tenta atualizar pacotes Debian e retirar ferramentas Python de instalacao que nao sao necessarias em runtime. O novo resultado precisa ser analisado, inclusive CVEs sem versao corrigida. Nao se presume ausencia de vulnerabilidades. Scan atual: $scanStatus.
- Imagem candidata: $script:finalImageId.
- O teste de recuperacao, quando executado, usa uma imagem anterior local por ID em container descartavel, sem trocar o servico publico nem expor uma porta. Nao simula todos os aspectos de um rollback ECS.
- Terraform foi apenas formatado/inicializado/validado. Nenhum recurso AWS criado, nenhum plan/apply realizado. ECR, CloudWatch e SNS continuam sendo uma fundacao parcial proposta.
- ChatGPT auxiliou na geracao inicial, na analise das falhas e neste script; o candidato deve revisar as alteracoes, conferir resultados e justificar riscos residuais. Nenhum secret real foi incluido nesta evidencia.
- GitHub Actions, URL da execucao e SHA: preencher depois de publicar e verificar o pipeline.

Os logs brutos ficam localmente em .validation/ (ignorados no Git e Docker). Revisar os achados e registrar o aceite de risco antes de publicar.
"@
    Write-Utf8 $report ($body + "`n")
    $readme = Join-Path $root 'README.md'
    $r = [IO.File]::ReadAllText($readme)
    if (-not $r.Contains('docs/validacao-final.md')) {
        Write-Utf8 $readme ($r.TrimEnd() + "`n`n## Homologacao local atualizada`n`nConsulte [evidencias da homologacao mais recente](docs/validacao-final.md). Os resultados anteriores no registro inicial refletem o ambiente de geracao; o relatorio atualizado informa a execucao local e as pendencias de CI e seguranca.`n")
    }
}
try {
    Add-Ignore (Join-Path $root '.gitignore') '.validation/'
    Add-Ignore (Join-Path $root '.dockerignore') '.validation/'
    Ensure-Docker
    $null = Run-Logged 'Docker Engine' 'docker' @('info','--format','{{.ServerVersion}}')
    Record 'Docker Engine' 'APROVADO'

    # Preserve existing environment; generate a disposable local key only if absent.
    if (-not (Test-Path '.env')) {
        $bytes = New-Object byte[] 32
        $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
        try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
        $key = -join ($bytes | ForEach-Object { $_.ToString('x2') })
        Write-Utf8 (Join-Path $root '.env') "APP_ENV=local`nDJANGO_SECRET_KEY=$key`nDJANGO_ALLOWED_HOSTS=localhost,127.0.0.1`n"
        Remove-Variable key,bytes
    }

    $gunicornPath = Join-Path $root 'gunicorn.conf.py'
    $g = [IO.File]::ReadAllText($gunicornPath)
    if ($g -notmatch '(?m)^\s*control_socket_disable\s*=') {
        Write-Utf8 $gunicornPath ($g.TrimEnd() + "`n`n# Read-only root filesystem: no management socket required.`ncontrol_socket_disable = True`n")
    }
    # Preserve existing settings. Only patch the original formatter if found.
    $settings = Join-Path $root 'config/settings.py'
    $s = [IO.File]::ReadAllText($settings)
    $original = '"formatters": {"minimal": {"format": "%(levelname)s %(name)s"}},'
    if ($s.Contains($original)) {
        $formatter = @'
import logging


class PrivacyFormatter(logging.Formatter):
    """Avoid exposing sensitive request and exception details."""

    def format(self, record):
        return f"{record.levelname} {record.name}"
'@
        $formatterFile = Join-Path $root 'config/privacy_logging.py'
        if (-not (Test-Path $formatterFile)) { Write-Utf8 $formatterFile ($formatter + "`n") }
        Write-Utf8 $settings ($s.Replace($original, '"formatters": {"minimal": {"()": "config.privacy_logging.PrivacyFormatter"}},'))
    }

    # Keep the old image available for an isolated recovery exercise.
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $oldId = & docker image inspect lacrei-health:local --format '{{.Id}}' 2>$null
        $hasOld = ($LASTEXITCODE -eq 0 -and $oldId)
    } finally { $ErrorActionPreference = $previous }
    if ($hasOld) {
        $baseline = "lacrei-health:rollback-$stamp"
        $null = Run-Logged 'Preservar imagem anterior' 'docker' @('image','tag',([string]$oldId),$baseline)
    }

    if (-not $SkipRemediation) {
        $df = Join-Path $root 'Dockerfile'
        $d = ([IO.File]::ReadAllText($df) -replace "`r`n","`n")
        if (-not $d.Contains('# lacrei-runtime-hardening-v1')) {
            $builder = 'FROM python:3.13-slim AS builder'
            $runtime = 'FROM python:3.13-slim AS runtime'
            $copy = 'COPY --from=builder /opt/venv /opt/venv'
            $check = '&& /opt/venv/bin/pip check'
            if ($d.Contains($builder) -and $d.Contains($runtime) -and $d.Contains($copy) -and $d.Contains($check)) {
                Write-Utf8 (Join-Path $work "Dockerfile-before-$stamp.bak") $d
                $base = @'
# lacrei-runtime-hardening-v1
FROM python:3.13-slim AS base
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*

FROM base AS builder
'@
                $d = $d.Replace($builder, $base).Replace($runtime,'FROM base AS runtime')
                $d = $d.Replace($check, ('&& /opt/venv/bin/pip check \' + "`n" + '    && /opt/venv/bin/python -m pip uninstall -y pip setuptools wheel'))
                $remove = @'
# The runtime needs the application, not package installation tools.
RUN /usr/local/bin/python -m pip uninstall -y pip setuptools wheel \
    && rm -rf /usr/local/lib/python3.13/ensurepip
COPY --from=builder /opt/venv /opt/venv
'@
                $d = $d.Replace($copy,$remove)
                Write-Utf8 $df ($d.TrimEnd() + "`n")
                Record 'Ajuste de seguranca do Dockerfile' 'APLICADO; requer novo scan'
            } else {
                Record 'Ajuste de seguranca do Dockerfile' 'PENDENTE; Dockerfile personalizado, nao sobrescrito'
            }
        } else { Record 'Ajuste de seguranca do Dockerfile' 'JA TINHA AJUSTE' }
    }

    $mount = "type=bind,source=$root,target=/app,readonly"
    $testCmd = 'set -e; python -m venv /tmp/test-venv && /tmp/test-venv/bin/pip install --no-cache-dir -r requirements-dev.txt && /tmp/test-venv/bin/pip check && /tmp/test-venv/bin/python -m ruff check --no-cache . && /tmp/test-venv/bin/python manage.py test --verbosity 2 && APP_ENV=production DJANGO_ALLOWED_HOSTS=api.example.com /tmp/test-venv/bin/python manage.py check --deploy --fail-level WARNING'
    $null = Run-Logged 'Ruff, testes Django, pip check e check deploy' 'docker' @('run','--rm','--env-file','.env','-e','APP_ENV=test','-e','PYTHONDONTWRITEBYTECODE=1','--mount',$mount,'-w','/app','python:3.13-slim','sh','-c',$testCmd)
    Record 'Ruff, testes, pip check e configuracao de producao' 'APROVADO'

    $null = Run-Logged 'Build atualizado - sem cache' 'docker' @('compose','build','--pull','--no-cache','api')
    Record 'Docker build' 'APROVADO'
    $script:finalImageId = (& docker image inspect lacrei-health:local --format '{{.Id}}').Trim()
    $null = Run-Logged 'Subir somente Lacrei API' 'docker' @('compose','up','-d','--no-build','api')
    $binding = (& docker compose port api 8000 | Select-Object -First 1)
    if (-not $binding -or $binding -notmatch '^127\.0\.0\.1:(\d+)$') { throw 'Esperava porta HTTP publicada exclusivamente em loopback.' }
    $url = "http://$binding/health"
    Wait-HostHealth $url
    $cid = (& docker compose ps -q api).Trim()
    for ($i=0; $i -lt 40; $i++) {
        $state = (& docker inspect --format '{{.State.Health.Status}}' $cid).Trim()
        if ($state -eq 'healthy') { break }
        Start-Sleep -Seconds 2
    }
    if ($state -ne 'healthy') { throw "Healthcheck Docker: $state" }
    $uid = (& docker compose exec -T api id -u).Trim()
    if ($uid -ne '10001') { throw "UID inesperado: $uid" }
    $ro = (& docker inspect --format '{{.HostConfig.ReadonlyRootfs}}' $cid).Trim()
    if ($ro -ne 'true') { throw 'Rootfs nao esta read-only.' }
    Record 'HTTP health, Docker healthy, UID 10001, rootfs read-only' 'APROVADO'
    $null = Run-Logged 'Logs da aplicacao' 'docker' @('compose','logs','--tail','30','api')
    Record 'Logs via Docker Compose' 'DISPONIVEIS; revisar erros'

    # Scout exit 2 means CVEs found; other nonzero exits mean the scan failed.
    Write-Host "`n=== Docker Scout (HIGH/CRITICAL) ===" -ForegroundColor Cyan
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & docker scout cves --only-severity critical,high --exit-code local://lacrei-health:local 2>&1 | ForEach-Object {
            $line = $_.ToString()
            Write-Host $line
            Add-Content -LiteralPath $scanFile -Value $line
        }
        $scoutCode = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    if ($scoutCode -eq 0) { $scanStatus = 'APROVADO no filtro HIGH/CRITICAL (sem achados reportados)' }
    elseif ($scoutCode -eq 2) { $scanStatus = 'ACHADOS HIGH/CRITICAL; revisar e tratar antes da entrega' }
    else { $scanStatus = "PENDENTE; scanner falhou com codigo $scoutCode" }
    Record 'Docker Scout HIGH/CRITICAL' $scanStatus

    $tf = 'hashicorp/terraform:1.15.9'
    $infra = (Resolve-Path '.\infra').Path
    $tfArgs = @('run','--rm','--mount',"type=bind,source=$infra,target=/workspace",'-w','/workspace',$tf)
    $null = Run-Logged 'Terraform fmt' 'docker' ($tfArgs + @('fmt'))
    $null = Run-Logged 'Terraform init sem backend' 'docker' ($tfArgs + @('init','-backend=false','-input=false'))
    $null = Run-Logged 'Terraform validate' 'docker' ($tfArgs + @('validate','-no-color'))
    Record 'Terraform fmt, init e validate (sem deploy)' 'APROVADO'

    # Isolated baseline recovery; no port mapping and no replacement of the active API.
    if ($baseline) {
        $name = "lacrei-rollback-$stamp"
        try {
            $code = Run-Logged 'Iniciar imagem anterior isolada' 'docker' @('run','-d','--name',$name,'--read-only','--tmpfs','/tmp:rw,nosuid,nodev,noexec,size=64m','--cap-drop','ALL','--security-opt','no-new-privileges','--env-file','.env','-e','APP_ENV=local','-e','DJANGO_ALLOWED_HOSTS=127.0.0.1,localhost',$baseline) -AllowFailure
            if ($code -ne 0) { throw 'Imagem anterior nao iniciou' }
            $ok = $false
            for ($i=0; $i -lt 30; $i++) {
                $health = & docker inspect --format '{{.State.Health.Status}}' $name
                if ($health -eq 'healthy') { $ok = $true; break }
                Start-Sleep -Seconds 2
            }
            if (-not $ok) { throw 'Imagem anterior nao ficou saudavel' }
            $null = Run-Logged 'Health da imagem anterior via rede interna' 'docker' @('exec',$name,'python','-c',"import json,urllib.request; assert json.load(urllib.request.urlopen('http://127.0.0.1:8000/health',timeout=3)) == {'status':'ok'}")
            Record 'Recuperacao local isolada da imagem anterior' 'APROVADO'
        } catch { Record 'Recuperacao local isolada da imagem anterior' 'PENDENTE; revisar log' }
        finally { $null = Run-Logged 'Limpar apenas container de teste' 'docker' @('rm','-f',$name) -AllowFailure }
    } else { Record 'Recuperacao local isolada da imagem anterior' 'NAO EXECUTADO; imagem anterior indisponivel' }

    # Independent repo, no staging or publication.
    if (-not (Test-Path '.git')) { $null = Run-Logged 'Inicializar repositorio local' 'git' @('init','-b','main') }
    $null = Run-Logged 'Confirmar .env ignorado' 'git' @('check-ignore','--','.env')
    $tracked = & git ls-files -- '.env' '.env.*'
    $bad = @($tracked | Where-Object { $_ -ne '.env.example' })
    if ($bad.Count -gt 0) { throw 'Arquivo .env rastreado; nao publique ate revisar historico e rotacionar segredos.' }
    Record 'Protecao .env no Git' 'APROVADO; revisar staging e historico antes do push'
} catch {
    $requiredOk = $false
    Write-Host "`nBLOQUEIO: $($_.Exception.Message)" -ForegroundColor Red
    Record 'Conclusao das etapas restantes' 'INTERROMPIDA; revisar erro no terminal'
} finally {
    Save-Report
    Write-Host "`nRelatorio: $report"
    Write-Host "Log local: $log"
    if (Test-Path $scanFile) { Write-Host "Scan local: $scanFile" }
    Write-Host "Nao houve push, envio de email ou criacao de recursos AWS."
}
if (-not $requiredOk) { exit 1 }
if ($scanStatus -notlike 'APROVADO*') { Write-Warning 'Homologacao funcional executada; pendencia de seguranca exige revisao.'; exit 2 }
Write-Host 'Homologacao local concluida. Revise a evidencia e publique o repositorio.' -ForegroundColor Green
