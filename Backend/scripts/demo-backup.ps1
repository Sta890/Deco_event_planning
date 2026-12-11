# Backup the local demo database to Backend/backups/.
# Usage (from Backend/):
#   powershell -ExecutionPolicy Bypass -File .\scripts\demo-backup.ps1
param(
    [string]$ComposeFile = "infras/compose.yml",
    [string]$DbName = "decoevent",
    [string]$DbPassword = "1234",
    [string]$BackupDir = "backups"
)

# Continue : les commandes natives (docker/mysqldump) ecrivent parfois sur
# stderr sans que ce soit une erreur. On verifie explicitement $LASTEXITCODE.
$ErrorActionPreference = "Continue"

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker CLI introuvable."
}

$backendRoot = Split-Path -Parent $PSScriptRoot
$composeFileAbs = Join-Path $backendRoot $ComposeFile
$envFile = Join-Path $backendRoot "infras/.env"

$dbNameExplicit = $PSBoundParameters.ContainsKey("DbName")
$dbPasswordExplicit = $PSBoundParameters.ContainsKey("DbPassword")

if (Test-Path $envFile) {
    Get-Content $envFile | ForEach-Object {
        if (-not $dbNameExplicit -and $_ -match '^\s*DB_NAME\s*=\s*(.+?)\s*$') {
            $script:DbName = $Matches[1].Trim('"').Trim("'")
        }
        if (-not $dbPasswordExplicit -and $_ -match '^\s*DB_PASSWORD\s*=\s*(.+?)\s*$') {
            $script:DbPassword = $Matches[1].Trim('"').Trim("'")
        }
    }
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

$backupDirAbs = if ([System.IO.Path]::IsPathRooted($BackupDir)) {
    $BackupDir
} else {
    Join-Path $backendRoot $BackupDir
}
New-Item -ItemType Directory -Force -Path $backupDirAbs | Out-Null

$file = Join-Path $backupDirAbs ("decoevent-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".sql")

Write-Host "Sauvegarde de la base '$DbName' vers $file..."
$cmd = "$dockerCmd exec -T -e MYSQL_PWD=$DbPassword db mysqldump -uroot --single-transaction --quick --databases $DbName --add-drop-database > `"$file`""
cmd /c $cmd

if ($LASTEXITCODE -ne 0) {
    if (Test-Path $file) {
        Remove-Item $file -Force -ErrorAction SilentlyContinue
    }
    throw "Echec du backup MySQL (code $LASTEXITCODE)."
}

$sizeKo = [math]::Round((Get-Item $file).Length / 1KB, 1)
Write-Host "Backup OK : $file ($sizeKo Ko)." -ForegroundColor Green
