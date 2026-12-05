# init.ps1 - Initialise Garage (layout, bucket, cle d'acces) puis demarre toute la stack.
# Usage (PowerShell, depuis ce dossier) :  .\init.ps1
$ErrorActionPreference = 'Continue'
Set-Location $PSScriptRoot

$Bucket  = 'strapi-uploads'
$KeyName = 'strapi-key'

function Garage { docker compose exec -T garage /garage @args }
function New-Secret {
  $b = New-Object byte[] 24
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  $rng.GetBytes($b)
  [Convert]::ToBase64String($b)
}

# 1) Fichier .env (secrets Strapi) -----------------------------------------
if (-not (Test-Path .env)) {
  Write-Host '>> Creation du fichier .env (secrets Strapi)'
  $lines = @(
    "APP_KEYS=$(New-Secret),$(New-Secret),$(New-Secret),$(New-Secret)",
    "API_TOKEN_SALT=$(New-Secret)",
    "ADMIN_JWT_SECRET=$(New-Secret)",
    "TRANSFER_TOKEN_SALT=$(New-Secret)",
    "ENCRYPTION_KEY=$(New-Secret)",
    "JWT_SECRET=$(New-Secret)",
    "S3_ACCESS_KEY_ID=",
    "S3_SECRET_ACCESS_KEY="
  )
  Set-Content -Path .env -Value $lines -Encoding ascii
}

# 2) Demarrage de Garage -----------------------------------------------------
Write-Host '>> Demarrage de Garage...'
docker compose up -d garage
$ready = $false
for ($i = 0; $i -lt 30; $i++) {
  docker compose exec -T garage /garage status *> $null
  if ($LASTEXITCODE -eq 0) { $ready = $true; break }
  Start-Sleep -Seconds 2
}
if (-not $ready) { Write-Host 'Garage ne repond pas (docker compose logs garage)'; exit 1 }

# 3) Layout du cluster (un seul noeud) --------------------------------------
$status = Garage status | Out-String
if ($status -match 'NO ROLE ASSIGNED') {
  Write-Host '>> Configuration du layout Garage'
  $nodeId = [regex]::Match($status, '(?m)^\s*([0-9a-f]{16})\s').Groups[1].Value
  if (-not $nodeId) { Write-Host "ID du noeud introuvable :`n$status"; exit 1 }
  Garage layout assign -z dc1 -c 10G $nodeId
  Garage layout apply --version 1
  Start-Sleep -Seconds 3
}

# 4) Bucket ----------------------------------------------------------------
Write-Host ">> Bucket '$Bucket'"
Garage bucket create $Bucket

# 5) Cle d'acces S3 pour Strapi ---------------------------------------------
$envText = Get-Content .env
if (-not ($envText -match '^S3_ACCESS_KEY_ID=.+')) {
  Write-Host ">> Creation de la cle d'acces '$KeyName'"
  $out    = Garage key create $KeyName | Out-String
  $id     = [regex]::Match($out, 'Key ID:\s*(\S+)').Groups[1].Value
  $secret = [regex]::Match($out, 'Secret key:\s*(\S+)').Groups[1].Value
  if (-not $id -or $secret -notmatch '^[0-9a-f]{64}$') {
    Write-Host "Impossible de lire la cle. Creez-la dans l'UI Garage (http://localhost:3909) puis renseignez S3_ACCESS_KEY_ID / S3_SECRET_ACCESS_KEY dans .env"
    Write-Host $out
    exit 1
  }
  $envText = $envText -replace '^S3_ACCESS_KEY_ID=.*', "S3_ACCESS_KEY_ID=$id" `
                      -replace '^S3_SECRET_ACCESS_KEY=.*', "S3_SECRET_ACCESS_KEY=$secret"
  Set-Content -Path .env -Value $envText -Encoding ascii
}
$keyId = ((Get-Content .env) -match '^S3_ACCESS_KEY_ID=') -replace '^S3_ACCESS_KEY_ID=', ''

# 6) Droits + acces public en lecture (mode website) ------------------------
Garage bucket allow --read --write --owner $Bucket --key $keyId
Garage bucket website --allow $Bucket

# 7) Demarrage de la stack complete ------------------------------------------
Write-Host '>> Build et demarrage de Strapi + interface Garage (1er build : plusieurs minutes)'
docker compose up -d --build

Write-Host ''
Write-Host 'Pret :'
Write-Host '  Strapi (admin)  : http://localhost:1337/admin   (1er demarrage : attendre 1 a 3 min)'
Write-Host '  Interface Garage: http://localhost:3909'
Write-Host '  Logs Strapi     : docker compose logs -f strapi'
