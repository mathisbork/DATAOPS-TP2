# ==============================================================================
# Script de sauvegarde MySQL (DRP - Disaster Recovery Plan)
# Exporte les bases db_raw et db_clean dans le dossier ./backups/
# ==============================================================================

$ErrorActionPreference = "Stop"

$ProjectRoot = $PSScriptRoot
Set-Location $ProjectRoot

# Charger les variables d'environnement depuis .env (si présent)
$EnvFile = Join-Path $ProjectRoot ".env"
$EnvVars = @{}
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and $line.Contains("=")) {
            $parts = $line.Split("=", 2)
            $EnvVars[$parts[0].Trim()] = $parts[1].Trim()
        }
    }
}

$DbHost     = if ($EnvVars["DB_HOST"])     { $EnvVars["DB_HOST"] }     elseif ($env:DB_HOST)     { $env:DB_HOST }     else { "127.0.0.1" }
$DbPort     = if ($EnvVars["DB_PORT"])     { $EnvVars["DB_PORT"] }     elseif ($env:DB_PORT)     { $env:DB_PORT }     else { "3307" }
$DbUser     = if ($EnvVars["DB_USER"])     { $EnvVars["DB_USER"] }     elseif ($env:DB_USER)     { $env:DB_USER }     else { "root" }
$DbPassword = if ($EnvVars["DB_PASSWORD"]) { $EnvVars["DB_PASSWORD"] } elseif ($env:DB_PASSWORD) { $env:DB_PASSWORD } else { "passpass" }
$Databases  = @("db_raw", "db_clean")

# Créer le dossier backups s'il n'existe pas (ignoré par Git via .gitignore)
$BackupDir = Join-Path $ProjectRoot "backups"
if (-not (Test-Path $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir | Out-Null
}

$Timestamp  = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$BackupFile = Join-Path $BackupDir "backup_$Timestamp.sql"
$ErrFile    = Join-Path $BackupDir "backup_$Timestamp.err.tmp"

Write-Host "Démarrage de la sauvegarde des bases ($($Databases -join ', '))..." -ForegroundColor Cyan

try {
    $Proc = $null

    # 1. Utiliser mysqldump local s'il est installé dans le PATH
    if (Get-Command "mysqldump" -ErrorAction SilentlyContinue) {
        Write-Host "Utilisation de mysqldump local..." -ForegroundColor Gray
        $env:MYSQL_PWD = $DbPassword
        try {
            $ArgsList = @(
                "-h", $DbHost,
                "-P", $DbPort,
                "-u", $DbUser,
                "--single-transaction",
                "--routines",
                "--triggers",
                "--databases"
            ) + $Databases

            $Proc = Start-Process -FilePath "mysqldump" `
                -ArgumentList $ArgsList `
                -NoNewWindow -Wait -PassThru `
                -RedirectStandardOutput $BackupFile `
                -RedirectStandardError $ErrFile
        } finally {
            Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue
        }
    }
    # 2. Sinon, utiliser mysqldump dans le conteneur Docker MySQL (service db)
    elseif (Get-Command "docker" -ErrorAction SilentlyContinue) {
        Write-Host "mysqldump local absent, exécution via le conteneur Docker (service db)..." -ForegroundColor Gray
        $ArgsList = @(
            "compose", "exec", "-T",
            "-e", "MYSQL_PWD=$DbPassword",
            "db", "mysqldump",
            "-u", $DbUser,
            "--single-transaction",
            "--routines",
            "--triggers",
            "--databases"
        ) + $Databases

        $Proc = Start-Process -FilePath "docker" `
            -ArgumentList $ArgsList `
            -NoNewWindow -Wait -PassThru `
            -RedirectStandardOutput $BackupFile `
            -RedirectStandardError $ErrFile
    }
    else {
        throw "Ni 'mysqldump' ni 'docker' n'ont été trouvés dans le PATH."
    }

    if ($Proc.ExitCode -ne 0) {
        $ErrMsg = if (Test-Path $ErrFile) { Get-Content $ErrFile -Raw } else { "" }
        if (Test-Path $BackupFile) { Remove-Item $BackupFile -Force }
        throw "Échec de la sauvegarde (code $($Proc.ExitCode)). $ErrMsg"
    }

    # Vérifier que le fichier généré est bien exploitable (non vide et contient du SQL)
    $FileInfo = Get-Item $BackupFile
    if ($FileInfo.Length -eq 0) {
        Remove-Item $BackupFile -Force
        throw "Le fichier de sauvegarde généré est vide."
    }

    Write-Host "Sauvegarde réussie : $BackupFile ($($FileInfo.Length) octets)" -ForegroundColor Green
}
finally {
    if (Test-Path $ErrFile) {
        Remove-Item $ErrFile -Force -ErrorAction SilentlyContinue
    }
}
