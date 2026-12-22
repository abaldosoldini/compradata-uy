param(
    [string]$PgBin = 'C:\Program Files\PostgreSQL\18\bin'
)

$ErrorActionPreference = 'Stop'

function Invoke-PostgresTool {
    param([string]$Executable, [string[]]$Arguments)

    # Capture native diagnostics so connection details never reach the console.
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    $output = @(& $Executable @Arguments 2>&1)
    [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output = @($output | Where-Object { $_ -is [string] })
    }
}

$directConnection = $env:PGHOST -and $env:PGDATABASE -and $env:PGUSER
if (-not $directConnection -and -not $env:PGSERVICE) {
    throw 'Configurá PGHOST, PGDATABASE y PGUSER, o seleccioná un servicio con PGSERVICE.'
}

$sslMode = if ($env:PGSSLMODE) { $env:PGSSLMODE } else { 'verify-full' }
if ($sslMode -cnotin @('require', 'verify-ca', 'verify-full')) {
    throw 'PGSSLMODE debe exigir TLS: require, verify-ca o verify-full.'
}

$localData = [Environment]::GetFolderPath('LocalApplicationData')
if (-not $localData) { throw 'Windows no informó una carpeta LocalAppData.' }
$backupRoot = [IO.Path]::GetFullPath((Join-Path $localData 'CompraDataUY\backups'))
$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$excludedRoots = @($repoRoot, $env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial)
foreach ($root in $excludedRoots) {
    if (-not $root) { continue }
    $absoluteRoot = [IO.Path]::GetFullPath($root).TrimEnd('\', '/')
    if ($backupRoot.Equals($absoluteRoot, [StringComparison]::OrdinalIgnoreCase) -or
        $backupRoot.StartsWith("$absoluteRoot\", [StringComparison]::OrdinalIgnoreCase)) {
        throw 'La carpeta de respaldo debe quedar fuera del repositorio y de OneDrive.'
    }
}
for ($dir = [IO.DirectoryInfo]::new($backupRoot); $null -ne $dir; $dir = $dir.Parent) {
    if ($dir.Name -match '^OneDrive(?:$|[ -])' -or
        ($dir.Exists -and ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw 'La ruta de respaldo contiene una carpeta de OneDrive o una redirección.'
    }
}

$psql = Join-Path $PgBin 'psql.exe'
$pgDump = Join-Path $PgBin 'pg_dump.exe'
$pgRestore = Join-Path $PgBin 'pg_restore.exe'
foreach ($path in @($psql, $pgDump, $pgRestore)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw 'Indicá una carpeta bin que contenga psql, pg_dump y pg_restore.'
    }
}

$savedService = $env:PGSERVICE
$promptedPassword = -not $env:PGPASSWORD
try {
    if ($directConnection -and $savedService) {
        Remove-Item Env:PGSERVICE
    }
    if ($promptedPassword) {
        $password = Read-Host 'Contraseña de PostgreSQL' -AsSecureString
        try {
            if ($password.Length -eq 0) { throw 'La contraseña está vacía.' }
            $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
            try {
                $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
            } finally {
                [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
            }
        } finally {
            $password.Dispose()
        }
    }

    $connectionArg = "--dbname=sslmode=$sslMode"
    $schemaQuery = @'
SELECT nspname
FROM pg_namespace
WHERE nspname IN ('public', 'indicadores', 'etl')
ORDER BY nspname;
'@
    $probe = Invoke-PostgresTool $psql @('-XwAt', '--set=ON_ERROR_STOP=1', $connectionArg, '-c', $schemaQuery)
    $schemas = @($probe.Output | Where-Object { $_ -cin @('public', 'indicadores', 'etl') })
    if ($probe.ExitCode -ne 0 -or 'public' -notin $schemas -or 'indicadores' -notin $schemas) {
        throw 'No se verificó la conexión o faltan los esquemas public e indicadores. Revisá las variables PG, TLS y los permisos de lectura.'
    }

    $stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
    $backupDir = Join-Path $backupRoot "$stamp-$([Guid]::NewGuid().ToString('N').Substring(0, 8))"
    New-Item -ItemType Directory -Path $backupDir | Out-Null
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'
    ))
    Set-Acl -LiteralPath $backupDir -AclObject $acl

    $archive = Join-Path $backupDir 'observatorio.dump'
    $partial = "$archive.partial"
    $toc = Join-Path $backupDir 'observatorio.toc'
    $schemaArgs = @($schemas | ForEach-Object { "--schema=$_" })

    $dumpArgs = @('--no-password', '--format=custom', '--strict-names', $connectionArg, "--file=$partial") + $schemaArgs
    $dump = Invoke-PostgresTool $pgDump $dumpArgs
    if ($dump.ExitCode -ne 0) {
        throw "Falló pg_dump (código $($dump.ExitCode)). Si se creó un archivo en $backupDir, conserva la extensión .partial."
    }
} finally {
    if ($promptedPassword) {
        Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
    }
    if ($directConnection -and $savedService) { $env:PGSERVICE = $savedService }
}

$inventory = Invoke-PostgresTool $pgRestore @('--list', "--file=$toc", $partial)
if ($inventory.ExitCode -ne 0) { throw 'pg_restore no pudo leer el inventario del respaldo.' }
$materialized = @(Select-String -LiteralPath $toc -Pattern ' MATERIALIZED VIEW DATA indicadores ').Count
$publicTables = @(Select-String -LiteralPath $toc -Pattern ' TABLE DATA public ').Count
if ($materialized -ne 21 -or $publicTables -lt 9) {
    throw "Inventario inesperado: $materialized vistas materializadas y $publicTables tablas públicas en el respaldo."
}

$sha256 = (Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash.ToLowerInvariant()
"$sha256  observatorio.dump" |
    Set-Content -LiteralPath (Join-Path $backupDir 'observatorio.sha256') -Encoding ASCII
Move-Item -LiteralPath $partial -Destination $archive
[pscustomobject]@{
    Archivo = $archive
    Bytes = (Get-Item -LiteralPath $archive).Length
    SHA256 = $sha256
    VistasMaterializadas = $materialized
    TablasPublicas = $publicTables
}
