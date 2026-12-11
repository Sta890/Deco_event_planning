# Restore a local demo database dump.
# Usage (from Backend/):
#   powershell -ExecutionPolicy Bypass -File .\scripts\demo-restore.ps1 -File .\backups\decoevent-YYYYMMDD-HHMMSS.sql
param(
    [Parameter(Mandatory = $true)][string]$File,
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
    throw "Docker CLI introuvable."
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

$fileAbs = if ([System.IO.Path]::IsPathRooted($File)) {
    $File
} else {
    Join-Path $backendRoot $File
}

if (-not (Test-Path $fileAbs)) {
    throw "Dump introuvable : $fileAbs"
}

$dockerArgs = @("compose", "-f", $composeFileAbs)
if (Test-Path $envFile) {
    $dockerArgs += @("--env-file", $envFile)
}

function Quote-CmdArg {
    param([string]$Value)
    if ($Value -match '[\s"]') {
        return '"' + ($Value -replace '"', '\"') + '"'
    }
    return $Value
}

$dockerCmd = "docker " + (($dockerArgs | ForEach-Object { Quote-CmdArg $_ }) -join " ")
$baseUrl = "http://localhost:$HttpPort"

Write-Host "Arret de l'API..."
& docker @dockerArgs stop api
if ($LASTEXITCODE -ne 0) {
    throw "Impossible d'arreter l'API."
}

Write-Host "Restauration de '$DbName' depuis $fileAbs..."
$cmd = "$dockerCmd exec -T -e MYSQL_PWD=$DbPassword db mysql -uroot < `"$fileAbs`""
cmd /c $cmd

if ($LASTEXITCODE -ne 0) {
    throw "Echec de la restauration MySQL (code $LASTEXITCODE). L'API reste arretee."
}

Write-Host "Redemarrage de l'API..."
& docker @dockerArgs up -d api
if ($LASTEXITCODE -ne 0) {
    throw "Restauration OK mais demarrage de l'API impossible."
}

$health = $null
$deadline = (Get-Date).AddSeconds($TimeoutSeconds)
do {
    Start-Sleep -Seconds 3
    try {
        $health = Invoke-RestMethod -Uri "$baseUrl/api/health" -TimeoutSec 10
        if ($health.status -eq "UP") {
            break
        }
    } catch {
    }
} while ((Get-Date) -lt $deadline)

if ($null -eq $health -or $health.status -ne "UP") {
    throw "Restauration OK mais l'API n'a pas repondu UP dans les $TimeoutSeconds s."
}

Write-Host "Restauration OK : base '$DbName' restauree, API UP." -ForegroundColor Green
