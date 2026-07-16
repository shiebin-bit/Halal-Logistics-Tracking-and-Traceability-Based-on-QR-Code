[CmdletBinding()]
param(
    [string]$OutputRoot = "tmp/gcp-migration"
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker CLI is not installed."
}

docker info *> $null
if ($LASTEXITCODE -ne 0) {
    throw "Docker Engine is not running. Start Docker Desktop and try again."
}

$requiredContainers = @("halaltrack_mariadb", "halaltrack_app")
foreach ($container in $requiredContainers) {
    $running = docker inspect --format '{{.State.Running}}' $container 2>$null
    if ($LASTEXITCODE -ne 0 -or $running -ne "true") {
        throw "Required container is not running: $container"
    }
}

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$outputDirectory = Join-Path $OutputRoot $timestamp
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$resolvedOutput = (Resolve-Path $outputDirectory).Path

$databaseFile = Join-Path $resolvedOutput "database.sql.gz"
$storageFile = Join-Path $resolvedOutput "storage-public.tar.gz"
$countsFile = Join-Path $resolvedOutput "table-counts.tsv"
$accountsFile = Join-Path $resolvedOutput "demo-accounts.tsv"

docker exec halaltrack_mariadb sh -lc 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mariadb-dump --user=root --single-transaction --quick --routines --triggers --events --default-character-set=utf8mb4 "$MYSQL_DATABASE" | gzip -9 > /tmp/halaltrack-migration.sql.gz'
if ($LASTEXITCODE -ne 0) { throw "Database export failed." }
docker cp halaltrack_mariadb:/tmp/halaltrack-migration.sql.gz $databaseFile
docker exec halaltrack_mariadb rm -f /tmp/halaltrack-migration.sql.gz

docker exec halaltrack_mariadb sh -lc 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD"; export MYSQL_PWD; : > /tmp/halaltrack-table-counts.tsv; mariadb --user=root --batch --skip-column-names "$MYSQL_DATABASE" -e "SELECT table_name FROM information_schema.tables WHERE table_schema = DATABASE() ORDER BY table_name;" | while IFS= read -r table_name; do case "$table_name" in (*[!a-zA-Z0-9_]*) exit 1;; esac; table_count="$(mariadb --user=root --batch --skip-column-names "$MYSQL_DATABASE" -e "SELECT COUNT(*) FROM $table_name;")"; printf "%s\t%s\n" "$table_name" "$table_count" >> /tmp/halaltrack-table-counts.tsv; done'
if ($LASTEXITCODE -ne 0) { throw "Table count export failed." }
docker cp halaltrack_mariadb:/tmp/halaltrack-table-counts.tsv $countsFile
docker exec halaltrack_mariadb rm -f /tmp/halaltrack-table-counts.tsv

docker exec halaltrack_mariadb sh -lc 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mariadb --user=root --batch --skip-column-names "$MYSQL_DATABASE" -e "SELECT email, role, registration_status FROM users WHERE email IN (\"admin@halalchain.my\",\"ali@processor.com\",\"driver@logistics.com\",\"manager@retailer.com\") ORDER BY email;" > /tmp/halaltrack-demo-accounts.tsv'
if ($LASTEXITCODE -ne 0) { throw "Demo account verification failed." }
docker cp halaltrack_mariadb:/tmp/halaltrack-demo-accounts.tsv $accountsFile
docker exec halaltrack_mariadb rm -f /tmp/halaltrack-demo-accounts.tsv

docker exec halaltrack_app sh -lc 'tar -czf /tmp/halaltrack-storage-public.tar.gz -C /var/www/storage/app/public .'
if ($LASTEXITCODE -ne 0) { throw "Public storage export failed." }
docker cp halaltrack_app:/tmp/halaltrack-storage-public.tar.gz $storageFile
docker exec halaltrack_app rm -f /tmp/halaltrack-storage-public.tar.gz

$demoAccountCount = (Get-Content $accountsFile | Where-Object { $_.Trim() }).Count
if ($demoAccountCount -ne 4) {
    throw "Expected four demo accounts but exported $demoAccountCount. DNS cutover must not proceed."
}

$hashLines = foreach ($file in @($databaseFile, $storageFile, $countsFile, $accountsFile)) {
    $hash = Get-FileHash -Algorithm SHA256 $file
    "{0}  {1}" -f $hash.Hash.ToLowerInvariant(), (Split-Path $file -Leaf)
}
$hashLines | Set-Content -Encoding ascii (Join-Path $resolvedOutput "SHA256SUMS")

Write-Output "Migration package created: $resolvedOutput"
Write-Output "Verified demo accounts: $demoAccountCount"
Get-ChildItem $resolvedOutput | Select-Object Name, Length
