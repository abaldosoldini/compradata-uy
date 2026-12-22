# Activación del endurecimiento en staging

Aplicación autorizada exclusivamente para staging. Ejecutar por fases y detenerse ante el primer fallo. El ensayo revisado registró cero tablas base legibles por `anon`, 16 funciones ejecutables en `compradata_api`, paridad de las dos `SECURITY DEFINER` con datos, 220 respuestas JSON idénticas y las 14 coincidencias MD5. Terminó con rollback. Las 16 funciones de implementación en `public` y tres auxiliares en `indicadores` siguen siendo ejecutables en PostgreSQL por diseño. PostgREST expondrá únicamente `compradata_api` sobre el puerto local existente.

## Preparar referencias HTTP desde Windows

Abrir un túnel en una terminal PowerShell y dejarlo activo. El puerto local 33000 apunta exclusivamente al loopback del VPS.

```powershell
$Vps = "$(Read-Host 'Usuario SSH del VPS')@2.29.111.179"
ssh.exe -N -o ExitOnForwardFailure=yes -L 127.0.0.1:33000:127.0.0.1:33000 $Vps
```

En otra terminal, transferir los scripts y la matriz. Preparar la referencia HTTP antes de detener PostgREST. Elegir un OCID de 2025 con artículos y proveedores y un organismo de 2025 con artículos adjudicados. Usar términos que devuelvan resultados para el organismo y el proveedor del fixture. La captura comprueba que los datos cumplan esas condiciones.

```powershell
$Repo = 'C:\Users\abald\OneDrive\Documentos\GitHub\compradata-uy'
$Vps = "$(Read-Host 'Usuario SSH del VPS')@2.29.111.179"
$Archivos = @('harden-staging.sql', 'audit-anon.sql', 'audit-reader.sql', 'check-original-indicators.sql') |
    ForEach-Object { Join-Path "$Repo\infra\vps" $_ }
$Archivos += Join-Path ([IO.Path]::GetTempPath()) 'matriz-indicadores.csv'
scp.exe @Archivos "${Vps}:compradata-ensayo/"
if ($LASTEXITCODE -ne 0) { throw 'Transferencia incompleta' }

$Pruebas = Join-Path ([IO.Path]::GetTempPath()) ('compradata-http-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $Pruebas | Out-Null
$matriz = @(Import-Csv -LiteralPath (Join-Path ([IO.Path]::GetTempPath()) 'matriz-indicadores.csv') -Encoding UTF8 |
    ForEach-Object {
        $familia = if ([int]$_.fam -eq -1) { $null } else { [int]$_.fam }
        $modalidad = if ($_.mod -eq '') { $null } else { $_.mod }
        [ordered]@{ p_anio = [int]$_.anio; p_familia = $familia; p_modalidad = $modalidad }
    })
if ($matriz.Count -ne 220) { throw 'Matriz inesperada' }
$utf8 = [Text.UTF8Encoding]::new($false)
[IO.File]::WriteAllText((Join-Path $Pruebas 'matriz.json'), (ConvertTo-Json -InputObject $matriz -Depth 4), $utf8)
$fixtures = @{
    ocid = (Read-Host 'OCID de 2025')
    organismo = (Read-Host 'ID del organismo de 2025')
    proveedor = (Read-Host 'ID del proveedor de 2025')
    textoOrganismo = (Read-Host 'Texto que encuentra al organismo')
    textoProveedor = (Read-Host 'Texto que encuentra al proveedor')
}
[IO.File]::WriteAllText((Join-Path $Pruebas 'fixtures.json'), (ConvertTo-Json $fixtures), $utf8)
node "$Repo\infra\vps\check-staging-rpc.mjs" capture "$Pruebas\fixtures.json" "$Pruebas\matriz.json" "$Pruebas\baseline.json"
if ($LASTEXITCODE -ne 0) { throw 'La línea base falló. No continuar.' }
$Pruebas
```

Mantener los datos de staging sin refrescos entre captura y validación para que los hashes midan el cambio de permisos y API.

## VPS de staging, respaldo y comprobaciones previas

Ejecutar [backup-staging.sh](../infra/vps/backup-staging.sh) mediante `source` en Bash. Usa los archivos SQL ya transferidos a `~/compradata-ensayo`, verifica el destino y los ajustes activos, comprueba el inventario del dump y verifica las sumas SHA-256. Si el arranque original usó `--env-file`, definir antes `STAGING_COMPOSE_ENV_FILE` con su ruta absoluta y conservar el respaldo privado.

```powershell
$Vps = "$(Read-Host 'Usuario SSH del VPS')@2.29.111.179"
scp.exe 'C:\Users\abald\OneDrive\Documentos\GitHub\compradata-uy\infra\vps\backup-staging.sh' "${Vps}:compradata-ensayo/"
```

```bash
source "$HOME/compradata-ensayo/backup-staging.sh"
```

El script conserva las variables y los arrays de comandos en esa terminal. Para recuperar el contexto en otra sesión Bash, usar el comando `source` que imprime al terminar, apuntando a `contexto-staging.env` dentro del respaldo privado. Si falla una comprobación, el script termina antes de continuar. El script muestra el espacio disponible y el tamaño de la base antes del dump. El archivo candidato de PostgREST queda dentro del respaldo.

## Generar y verificar la reversión antes de aplicar

Continuar en la misma terminal. El ensayo aplica los cambios de forma provisional, exporta y ejecuta las sentencias inversas, comprueba que vuelvan los permisos esperados y termina con `ROLLBACK`. PostgREST puede seguir activo durante esta preparación. La ejecución definitiva exige que el inverso generado sea idéntico al verificado.

```bash
job=$(docker exec "$pg" mktemp -d /tmp/compradata-activacion.XXXXXXXX)
printf '%s\n' "$job" > "$backup/rollback-container-workdir.txt"
docker exec -i -w "$job" "$pg" psql -X -v ON_ERROR_STOP=1 \
  -U compradata_bootstrap -d compradata -v staging_id="$staging_id" \
  -v apply=false -v prepare_rollback=true \
  < "$backup/harden-staging.sql" | tee "$backup/ensayo-inverso.txt"
grep -Fxq 'SQL inverso verificado' "$backup/ensayo-inverso.txt"
grep -Fxq ROLLBACK "$backup/ensayo-inverso.txt"
docker cp "$pg:$job/rollback-permisos-staging.sql" "$backup/rollback-permisos-staging.sql"
test -s "$backup/rollback-permisos-staging.sql"
chmod 600 "$backup/rollback-permisos-staging.sql"
(cd "$backup" && sha256sum rollback-permisos-staging.sql >> SHA256SUMS)
docker cp "$backup/rollback-permisos-staging.sql" "$pg:$job/rollback-verificado.sql"
```

## Aplicar y arrancar solo PostgREST de staging

Transferir [activate-staging.sh](../infra/vps/activate-staging.sh) al VPS desde PowerShell. Ejecutar con la ruta del respaldo verificado.

```powershell
$Vps = "$(Read-Host 'Usuario SSH del VPS')@2.29.111.179"
scp.exe 'C:\Users\abald\OneDrive\Documentos\GitHub\compradata-uy\infra\vps\activate-staging.sh' "${Vps}:compradata-ensayo/"
```

```bash
bash "$HOME/compradata-ensayo/activate-staging.sh" activate /root/compradata-activacion.dIzExSSW
```

El script comprueba las sumas del respaldo, la copia del inverso en el contenedor, el destino de PostgreSQL y el puerto local de PostgREST antes de detener el servicio. Luego ejecuta la migración, cambia el esquema expuesto, recrea únicamente PostgREST y valida las 220 combinaciones de `compradata_api` bajo `anon` contra la referencia histórica. Si falla una comprobación después de detener PostgREST, intenta revertir la operación. Si no puede consultar PostgreSQL para determinar el estado del esquema, deja la activación detenida y conserva el respaldo para el reintento manual.

## Validación HTTP y frontend desde Windows

Conservar el túnel y los mismos fixtures, matriz y captura de la primera fase. El modo `verify` prueba las 16 RPC, resultados con datos y vacíos, los siete bloques de indicadores, las cuatro funciones excluidas, tablas base, una función auxiliar, una materialización interna y el rechazo de perfiles `public` e `indicadores`.

```powershell
node "$Repo\infra\vps\check-staging-rpc.mjs" verify "$Pruebas\fixtures.json" "$Pruebas\matriz.json" "$Pruebas\baseline.json" |
    Tee-Object -FilePath "$Pruebas\validacion-http.txt"
if ($LASTEXITCODE -ne 0) { throw 'Falló la validación de staging' }
```

El cliente pide rutas `/rest/v1/rpc/...`, mientras que PostgREST escucha `/rpc/...`. Usar un proxy Vite de prueba, configurado en el directorio temporal de la validación. Ejecutar en una terminal local separada con las variables anteriores disponibles. Si falta Vite, instalar las dependencias del frontend antes con `npm ci` en el directorio correspondiente.

```powershell
$Proxy = Join-Path $Pruebas 'vite-staging.config.mjs'
@'
export default {
  server: {
    host: '127.0.0.1',
    port: 5174,
    strictPort: true,
    proxy: {
      '/rest/v1/rpc/': {
        target: 'http://127.0.0.1:33000',
        changeOrigin: true,
        rewrite: path => path.replace(/^\/rest\/v1/, ''),
      },
    },
  },
}
'@ | Set-Content -LiteralPath $Proxy -Encoding ascii
Set-Location "$Repo\frontend"
$env:VITE_SUPABASE_URL = 'http://127.0.0.1:5174'
$env:VITE_SUPABASE_PUBLISHABLE_KEY = 'prueba-compatible'
npm run dev -- --config "$Proxy"
```

Abrir `http://127.0.0.1:5174` y verificar inicio, indicadores y filtros de año, meses y filtros combinados. Probar organismos, proveedores, artículos y el detalle de un llamado. Comprobar resultados vacíos y confirmar en la pestaña Red que las llamadas usan el origen local y devuelven HTTP 200 para las rutas autorizadas. Detener Vite y el túnel al terminar. El proxy se usa solo en la prueba local.

## Rollback y conservación de evidencia

Si falla una validación HTTP o del frontend, ejecutar en el VPS el modo `rollback` con el mismo respaldo. Este modo carga el contexto guardado, detiene PostgREST, aplica el inverso si existe el esquema y restaura la configuración original del servicio.

```bash
bash "$HOME/compradata-ensayo/activate-staging.sh" rollback /root/compradata-activacion.dIzExSSW
```

Desde Windows, repetir `capture` con un nombre nuevo como `baseline-rollback.json` y comparar su hash de archivo SHA-256 con `baseline.json` usando `Get-FileHash`. Conservar el informe del ensayo, la captura y la validación HTTP, el log de aplicación, las auditorías de antes y después, los manifiestos, la configuración original, el dump y el SQL inverso. Guardar los respaldos con credenciales y datos fuera del repositorio en almacenamiento privado. Si la aplicación se revirtió antes de confirmar, restaurar el servicio desde su configuración anterior sin ejecutar el inverso.
