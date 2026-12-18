# Candidate build/test/scan, promote only if all pass. Run in the Lacrei root.
$ErrorActionPreference = 'Stop'
foreach ($f in @('Dockerfile','manage.py','compose.yaml','.env','requirements.txt','gunicorn.conf.py','docs/validacao-final.md')) {
    if (-not (Test-Path $f)) { throw "Execute na raiz do projeto Lacrei. Ausente: $f" }
}
$root = (Get-Location).Path
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$work = Join-Path $root '.validation'
New-Item -ItemType Directory -Force $work | Out-Null
$file = Join-Path $work "Dockerfile.alpine-$stamp"
$log = Join-Path $work "alpine-$stamp.log"
$scanLog = Join-Path $work "scout-alpine-$stamp.log"
$tag = "lacrei-health:alpine-$stamp"
$oldTag = "lacrei-health:pre-alpine-$stamp"
$name = "lacrei-alpine-check-$stamp"
$backup = Join-Path $work "Dockerfile-pre-alpine-$stamp.bak"
$scanState = 'PENDENTE'
$tests = 'PENDENTE'
$health = 'PENDENTE'
$promoted = $false
$changed = $false
$candidateId = ''
$exitCode = 1

function Run-Docker([string]$title, [string[]]$dockerArgs, [switch]$AllowFailure, [string]$outputFile = $log) {
    Write-Host "`n=== $title ===" -ForegroundColor Cyan
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & docker @dockerArgs 2>&1 | ForEach-Object {
            $line = $_.ToString()
            Write-Host $line
            Add-Content -LiteralPath $outputFile -Value $line
        }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    if (-not $AllowFailure -and $code -ne 0) { throw "$title falhou (exit $code)" }
    return [int]$code
}

$dockerfile = @'
# Candidate: Alpine, Python 3.13, without package installation tools in runtime.
FROM python:3.13.18-alpine3.25 AS base
RUN apk upgrade --no-cache

FROM base AS builder
ENV PIP_DISABLE_PIP_VERSION_CHECK=1
WORKDIR /build
COPY requirements.txt .
RUN python -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r requirements.txt \
    && /opt/venv/bin/pip check \
    && /opt/venv/bin/python -m pip uninstall -y pip setuptools wheel

FROM base AS runtime
ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
RUN addgroup -S -g 10001 app \
    && adduser -S -D -H -u 10001 -G app -s /sbin/nologin app
WORKDIR /app
RUN /usr/local/bin/python -m pip uninstall -y pip setuptools wheel \
    && rm -rf /usr/local/lib/python3.13/ensurepip
COPY --from=builder /opt/venv /opt/venv
COPY manage.py gunicorn.conf.py ./
COPY config ./config
COPY health ./health
USER 10001:10001
EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/_internal/health', timeout=2).close()"]
CMD ["gunicorn", "--config", "gunicorn.conf.py", "config.wsgi:application"]
'@
[IO.File]::WriteAllText($file, $dockerfile + "`n", $utf8)

try {
    $null = Run-Docker 'Docker Engine' @('info','--format','{{.ServerVersion}}')
    $null = Run-Docker 'Build candidato Alpine (Dockerfile ativo preservado)' @('build','--pull','--no-cache','-f',$file,'-t',$tag,'.')
    $candidateId = (& docker image inspect $tag --format '{{.Id}}').Trim()
    if ($LASTEXITCODE -ne 0 -or -not $candidateId) { throw 'Nao conseguiu identificar a imagem candidata.' }
    $harden = @('--read-only','--tmpfs','/tmp:rw,nosuid,nodev,noexec,size=64m','--cap-drop','ALL','--security-opt','no-new-privileges','--network','none','--env-file','.env','--memory','512m','--cpus','1')
    $null = Run-Docker 'Testes Django no runtime Alpine' (@('run','--rm') + $harden + @('-e','APP_ENV=test',$tag,'python','manage.py','test','--verbosity','2'))
    $null = Run-Docker 'Check producao no runtime Alpine' (@('run','--rm') + $harden + @('-e','APP_ENV=production','-e','DJANGO_ALLOWED_HOSTS=api.example.com',$tag,'python','manage.py','check','--deploy','--fail-level','WARNING'))
    $tests = 'APROVADO'
    $null = Run-Docker 'Subir candidato isolado, sem portas publicadas' (@('run','-d','--name',$name) + $harden + @('-e','APP_ENV=local','-e','DJANGO_ALLOWED_HOSTS=localhost,127.0.0.1',$tag))
    try {
        $ready = $false
        for ($i=0; $i -lt 45; $i++) {
            $state = & docker inspect --format '{{.State.Health.Status}}' $name
            if ($state -eq 'healthy') { $ready = $true; break }
            Start-Sleep -Seconds 2
        }
        if (-not $ready) { throw 'Candidato Alpine nao ficou healthy' }
        $null = Run-Docker 'Health via loopback interno' @('exec',$name,'python','-c',"import json,urllib.request; assert json.load(urllib.request.urlopen('http://127.0.0.1:8000/health',timeout=3))=={'status':'ok'}")
        $uid = (& docker exec $name id -u).Trim()
        $ro = (& docker inspect --format '{{.HostConfig.ReadonlyRootfs}}' $name).Trim()
        if ($uid -ne '10001' -or $ro -ne 'true') { throw "Hardening inesperado: UID=$uid RO=$ro" }
        $null = Run-Docker 'Logs candidato' @('logs','--tail','30',$name)
        $health = 'APROVADO'
    } finally { $null = Run-Docker 'Limpar apenas container de teste' @('rm','-f',$name) -AllowFailure }

    $code = Run-Docker 'Docker Scout HIGH/CRITICAL' @('scout','cves','--only-severity','critical,high','--exit-code',"local://$tag") -AllowFailure -outputFile $scanLog
    if ($code -eq 2) {
        $scanState = 'ACHADOS HIGH/CRITICAL; candidato nao promovido'
        $exitCode = 2
    } elseif ($code -ne 0) {
        $scanState = "PENDENTE; erro scanner $code; candidato nao promovido"
        $exitCode = 2
    } else {
        $scanState = 'APROVADO no filtro HIGH/CRITICAL; nenhum achado reportado'
        Copy-Item -LiteralPath Dockerfile -Destination $backup
        $null = Run-Docker 'Preservar imagem Debian anterior' @('tag','lacrei-health:local',$oldTag)
        $changed = $true
        [IO.File]::WriteAllText((Join-Path $root 'Dockerfile'), $dockerfile + "`n", $utf8)
        $null = Run-Docker 'Promover exatamente a imagem Alpine validada' @('tag',$tag,'lacrei-health:local')
        $null = Run-Docker 'Recriar somente API Lacrei' @('compose','up','-d','--no-build','--force-recreate','api')
        $binding = & docker compose port api 8000 | Select-Object -First 1
        if (-not $binding -or $binding -notmatch '^127\.0\.0\.1:\d+$') { throw 'Porta API inesperada' }
        $url = "http://$binding/health"
        $ready = $false
        for ($i=0; $i -lt 45; $i++) {
            try {
                $resp = Invoke-RestMethod -Uri $url -TimeoutSec 3
                $cid = (& docker compose ps -q api).Trim()
                $state = & docker inspect --format '{{.State.Health.Status}}' $cid
                $activeId = (& docker inspect --format '{{.Image}}' $cid).Trim()
                if ($resp.status -eq 'ok' -and $state -eq 'healthy' -and $activeId -eq $candidateId) { $ready = $true; break }
            } catch {}
            Start-Sleep -Seconds 2
        }
        if (-not $ready) { throw 'Promocao falhou na validacao HTTP/health/ID' }
        $promoted = $true
        $exitCode = 0
    }
} catch {
    Write-Host "BLOQUEIO: $($_.Exception.Message)" -ForegroundColor Red
    if ($changed -and -not $promoted) {
        Write-Warning 'Restaurando Dockerfile e imagem anteriores.'
        Copy-Item -LiteralPath $backup -Destination Dockerfile -Force
        $null = Run-Docker 'Restaurar tag anterior' @('tag',$oldTag,'lacrei-health:local') -AllowFailure
        $null = Run-Docker 'Restaurar API anterior' @('compose','up','-d','--no-build','--force-recreate','api') -AllowFailure
    }
} finally {
    $report = Join-Path $root 'docs/validacao-final.md'
    $lines = ''
    if (Test-Path $scanLog) {
        $summary = Get-Content -LiteralPath $scanLog | Where-Object { $_ -match '^\s*(CRITICAL|HIGH)\s+\d+' -or $_ -match '^\s*x\s+(CRITICAL|HIGH)\s+(CVE-|GHSA-)' }
        $lines = ($summary | ForEach-Object { '- ' + $_.Trim() }) -join "`n"
    }
    $section = @"

## Nova avaliacao: imagem Alpine ($stamp)

- Motivo: a imagem Debian atualizada apresentou 2 CVEs criticas e 1 alta associadas ao pacote-fonte Perl (CVE-2026-151128, CVE-2026-151129 e CVE-2026-148636), sem versao corrigida indicada pelo Scout.
- Experimento: base Python 3.13.18 Alpine 3.25, atualizacao de pacotes, sem pip/setuptools/wheel no runtime. Alpine usa musl em vez de glibc; a compatibilidade precisa ser validada novamente. Nao removemos componentes essenciais do Debian.
- ID candidato: $candidateId
- Testes Django e check de producao no candidato: $tests
- Health, UID e rootfs read-only: $health
- Scout HIGH/CRITICAL: $scanState
- Promocao local da imagem candidata: $promoted
$lines

O resultado representa a varredura realizada nesta data, nao garantia permanente de ausencia de CVEs. Sem deploy AWS, push ou envio de email.
"@
    [IO.File]::AppendAllText($report,$section + "`n",$utf8)
    Write-Host "`nRESULTADO: $scanState"
    Write-Host "Testes: $tests | Health: $health | Promovida: $promoted"
    Write-Host "Evidencia: $report"
    Write-Host "Logs locais: $log / $scanLog"
}
exit $exitCode
