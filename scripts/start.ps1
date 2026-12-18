$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
if (-not (Test-Path .env)) {
    $bytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    $key = -join ($bytes | ForEach-Object { $_.ToString('x2') })
    @("APP_ENV=local", "DJANGO_SECRET_KEY=$key", "DJANGO_ALLOWED_HOSTS=localhost,127.0.0.1") | Set-Content -Encoding ascii .env
    Remove-Variable key,bytes
}
docker info --format '{{.ServerVersion}}'
if ($LASTEXITCODE -ne 0) { throw 'Inicie o Docker Desktop ou conecte ao Docker do HOMELAB.' }
docker compose up -d --build
if ($LASTEXITCODE -ne 0) { throw 'Falha no Docker Compose.' }
for ($i=0; $i -lt 30; $i++) {
    try {
        $response = Invoke-RestMethod -Uri 'http://127.0.0.1:8000/health' -TimeoutSec 2
        if ($response.status -eq 'ok') { Write-Host 'Health check OK'; exit 0 }
    } catch { Start-Sleep -Seconds 2 }
}
docker compose logs --tail 30
throw 'Health check não respondeu.'
