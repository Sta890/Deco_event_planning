# Reset the local demo database and restart the API.
# Usage (from Backend/):
#   powershell -ExecutionPolicy Bypass -File .\scripts\demo-reset.ps1
param(
    [string]$ComposeFile = "infras/compose.yml",
    [string]$DbName = "decoevent",
    [string]$DbPassword = "1234",
    [int]$HttpPort = 8070,
    [int]$TimeoutSeconds = 360
)

# Continue : les commandes natives (docker/mysql) ecrivent parfois sur stderr
# sans que ce soit une erreur. On verifie explicitement $LASTEXITCODE.
$ErrorActionPreference = "Continue"

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker CLI introuvable. Demarrez Docker Desktop puis reessayez."
}

$backendRoot = Split-Path -Parent $PSScriptRoot
$composeFileAbs = Join-Path $backendRoot $ComposeFile
$envFile = Join-Path $backendRoot "infras/.env"

$dbNameExplicit = $PSBoundParameters.ContainsKey("DbName")
$dbPasswordExplicit = $PSBoundParameters.ContainsKey("DbPassword")
$httpPortExplicit = $PSBoundParameters.ContainsKey("HttpPort")

if (Test-Path $envFile) {
    Get-Content $envFile | ForEach-Object {
        if (-not $dbNameExplicit -and $_ -match '^\s*DB_NAME\s*=\s*(.+?)\s*$') {
            $script:DbName = $Matches[1].Trim('"').Trim("'")
        }
        if (-not $dbPasswordExplicit -and $_ -match '^\s*DB_PASSWORD\s*=\s*(.+?)\s*$') {
            $script:DbPassword = $Matches[1].Trim('"').Trim("'")
        }
        if (-not $httpPortExplicit -and $_ -match '^\s*HTTP_PORT\s*=\s*(\d+)\s*$') {
            $script:HttpPort = [int]$Matches[1]
        }
    }
}

$compose = @("compose", "-f", $composeFileAbs)
if (Test-Path $envFile) {
    $compose += @("--env-file", $envFile)
}

$baseUrl = "http://localhost:$HttpPort"

Push-Location $backendRoot
try {
    Write-Host "[1/4] Verification de Docker..."
    & docker info *> $null
    if ($LASTEXITCODE -ne 0) {
        throw "Docker n'est pas demarre."
    }

    Write-Host "[2/4] Arret de l'API et demarrage de la base..."
    & docker @compose stop api
    & docker @compose up -d db
    if ($LASTEXITCODE -ne 0) {
        throw "Impossible de demarrer le service db."
    }

    $deadline = (Get-Date).AddSeconds(60)
    $dbReady = $false
    do {
        & docker @compose exec -T -e "MYSQL_PWD=$DbPassword" db mysqladmin ping -h 127.0.0.1 -uroot --silent *> $null
        if ($LASTEXITCODE -eq 0) {
            $dbReady = $true
            break
        }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)

    if (-not $dbReady) {
        throw "MySQL n'est pas pret. Verifiez: docker compose -f $ComposeFile logs db"
    }

    Write-Host "[3/4] Recreation de la base '$DbName'..."
    $sql = "DROP DATABASE IF EXISTS ``$DbName``; CREATE DATABASE ``$DbName`` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
    & docker @compose exec -T -e "MYSQL_PWD=$DbPassword" db mysql -uroot -e $sql
    if ($LASTEXITCODE -ne 0) {
        throw "Echec de la recreation de la base '$DbName'."
    }

    Write-Host "[4/4] Redemarrage de l'API (compilation Maven + seed)..."
    & docker @compose up -d api
    if ($LASTEXITCODE -ne 0) {
        throw "Impossible de demarrer le service api."
    }

    $health = $null
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        Start-Sleep -Seconds 3
        try {
            $health = Invoke-RestMethod -Uri "$baseUrl/api/health" -TimeoutSec 10 -ErrorAction Stop
            if ($health.status -eq "UP") {
                break
            }
        } catch {
        }
    } while ((Get-Date) -lt $deadline)

    if ($null -eq $health -or $health.status -ne "UP") {
        throw "L'API n'a pas repondu UP dans les $TimeoutSeconds s. Verifiez: docker compose -f $ComposeFile logs api"
    }

    # Le seed tourne au demarrage : on retente le login quelques secondes.
    $login = $null
    $deadline = (Get-Date).AddSeconds(30)
    do {
        try {
            $login = Invoke-RestMethod -Uri "$baseUrl/api/auth/login" -Method Post `
                -ContentType "application/json" `
                -Body (@{ email = "admin@facturepro.cm"; motDePasse = "1234" } | ConvertTo-Json) `
                -TimeoutSec 10 -ErrorAction Stop
            break
        } catch {
            Start-Sleep -Seconds 2
        }
    } while ((Get-Date) -lt $deadline)

    if ($null -eq $login) {
        throw "L'API est UP mais le login admin a echoue. Le seed a-t-il bien tourne ?"
    }

    # Le seed est un CommandLineRunner : le serveur HTTP repond avant sa fin.
    # On attend que le catalogue soit charge avant de rendre la main.
    $prestataireLogin = $null
    $deadline = (Get-Date).AddSeconds(60)
    do {
        try {
            $prestataireLogin = Invoke-RestMethod -Uri "$baseUrl/api/auth/login" -Method Post `
                -ContentType "application/json" `
                -Body (@{ email = "decorateur@facturepro.cm"; motDePasse = "1234" } | ConvertTo-Json) `
                -TimeoutSec 10 -ErrorAction Stop
            break
        } catch {
            Start-Sleep -Seconds 1
        }
    } while ((Get-Date) -lt $deadline)

    if ($null -eq $prestataireLogin) {
        throw "Le compte prestataire n'a pas ete cree par le seed."
    }

    $headers = @{ Authorization = "Bearer $($prestataireLogin.token)" }
    $seedReady = $false
    $articleCount = 0
    $deadline = (Get-Date).AddSeconds(60)
    do {
        try {
            $articles = Invoke-RestMethod -Uri "$baseUrl/api/prestataire/articles" -Headers $headers -TimeoutSec 10 -ErrorAction Stop
            $articleCount = $articles.Count
            if ($articleCount -ge 2) {
                $seedReady = $true
                break
            }
        } catch {
        }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $deadline)

    if (-not $seedReady) {
        throw "Le seed est incomplet : catalogue d'articles vide (attendu: >= 2)."
    }

    Write-Host "Reset OK. API UP, seed charge ($articleCount articles), login admin: $($login.email) ($($login.role))." -ForegroundColor Green
} finally {
    Pop-Location
}
