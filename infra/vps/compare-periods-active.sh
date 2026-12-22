#!/usr/bin/env bash
set -euo pipefail
umask 077

# Rebuild the two original SELECTs in a read-only transaction. The inverse is never executed.
inverse=${1:-sql/migrations/001_periodos_historicos.down.sql}
if (( $# > 1 )) || [[ ! -r "$inverse" ]]; then
  printf 'Uso: bash compare-periods-active.sh [ruta-a-la-migracion-inversa]\n' >&2
  exit 2
fi

legacy_select() {
  awk -v name="$1" '
    $0 == "CREATE MATERIALIZED VIEW indicadores." name " AS" { matches++; collecting=1; next }
    collecting && /;[[:space:]]*$/ { sub(/;[[:space:]]*$/, ""); print; collecting=0; complete++; next }
    collecting { print }
    END { if (matches != 1 || complete != 1) exit 1 }
  ' "$inverse"
}

legacy_indicators=$(legacy_select cache_indicadores_amplios)
legacy_options=$(legacy_select cache_opciones_globales)
target=$(docker container inspect --format '{{if and .State.Running (eq .Name "/compradata-restore-test")}}{{.Id}}{{end}}' compradata-restore-test)
[[ $target =~ ^[a-f0-9]{64}$ ]]
report=$(mktemp ./compradata-diferencias-etapa5.XXXXXXXX.txt)

{
  cat <<'SQL'
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '120s';
\timing on
\echo '=== Diez combinaciones anuales con distinta huella ==='
WITH anterior AS MATERIALIZED (
SQL
  printf '%s\n' "$legacy_indicators"
  cat <<'SQL'
), casos(anio, fam) AS (
    VALUES (2025,-1), (2025,3), (2025,4), (2025,5), (2025,12),
           (2026,-1), (2026,4), (2026,6), (2026,10), (2026,12)
), pares AS (
    SELECT c.anio, c.fam, a.datos AS anterior, b.datos AS activo
    FROM casos c LEFT JOIN anterior a ON (a.anio,a.fam,a.mod) = (c.anio,c.fam,'')
    LEFT JOIN indicadores.cache_indicadores_amplios b ON (b.anio,b.fam,b.mod) = (c.anio,c.fam,'')
)
SELECT p.anio, p.fam,
       encode(sha256(convert_to(p.anterior::text,'UTF8')), 'hex') AS huella_sql_anterior,
       encode(sha256(convert_to(p.activo::text,'UTF8')), 'hex') AS huella_activa,
       comparacion.bloques
FROM pares p
CROSS JOIN LATERAL (
    SELECT jsonb_object_agg(k.clave, CASE
        WHEN p.anterior IS NULL OR p.activo IS NULL THEN 'falta respuesta'
        WHEN k.antes IS NOT DISTINCT FROM k.despues THEN 'identico'
        WHEN k.clave = 'summary'
             AND (k.antes - 'actualizacion_fuente') = (k.despues - 'actualizacion_fuente')
            THEN 'solo metadato de fuente'
        WHEN jsonb_typeof(k.antes) = 'array' AND jsonb_typeof(k.despues) = 'array' THEN
            CASE WHEN (SELECT jsonb_agg(e ORDER BY e) FROM jsonb_array_elements(k.antes) e)
                   IS NOT DISTINCT FROM
                      (SELECT jsonb_agg(e ORDER BY e) FROM jsonb_array_elements(k.despues) e)
                 THEN 'solo orden' ELSE 'cambio de contenido' END
        ELSE 'cambio de contenido' END) AS bloques
    FROM (SELECT coalesce(a.key,b.key) AS clave, a.value AS antes, b.value AS despues
          FROM jsonb_each(coalesce(p.anterior,'{}')) a
          FULL JOIN jsonb_each(coalesce(p.activo,'{}')) b USING (key)) k
) comparacion
ORDER BY p.anio, p.fam;

\echo '=== Opciones globales: contenido y elegibilidad de familias retiradas ==='
WITH anterior AS MATERIALIZED (
SQL
  printf '%s\n' "$legacy_options"
  cat <<'SQL'
), pares AS (
    SELECT a.opciones AS anterior, b.opciones AS activo
    FROM anterior a CROSS JOIN indicadores.cache_opciones_globales b
), retiradas AS (
    SELECT value FROM pares CROSS JOIN LATERAL jsonb_array_elements(anterior->'categorias')
    EXCEPT
    SELECT value FROM pares CROSS JOIN LATERAL jsonb_array_elements(activo->'categorias')
), incorporadas AS (
    SELECT value FROM pares CROSS JOIN LATERAL jsonb_array_elements(activo->'categorias')
    EXCEPT
    SELECT value FROM pares CROSS JOIN LATERAL jsonb_array_elements(anterior->'categorias')
), elegibles AS (
    SELECT jsonb_build_object('familia_codigo', c.familia_codigo, 'familia', c.familia) AS value
    FROM indicadores.cache_categorias c JOIN publicacion.periodos_activos p USING (anio)
    WHERE c.familia_codigo IS NOT NULL
    UNION
    SELECT jsonb_build_object('familia_codigo', i.familia_codigo, 'familia', i.familia)
    FROM indicadores.cache_filtro_articulos i
    JOIN indicadores.cache_filtro_adjudicaciones a ON (a.ocid,a.id_fuente) = (i.ocid,i.adjudicacion_id)
    JOIN publicacion.periodos_activos p ON a.fecha >= p.inicio AND a.fecha < p.fin
)
SELECT encode(sha256(convert_to(anterior::text,'UTF8')), 'hex') AS huella_sql_anterior,
       encode(sha256(convert_to(activo::text,'UTF8')), 'hex') AS huella_activa,
       anterior->'organismos' = activo->'organismos' AS organismos_identicos,
       (SELECT jsonb_agg(e ORDER BY e) FROM jsonb_array_elements(anterior->'organismos') e)
           IS NOT DISTINCT FROM
       (SELECT jsonb_agg(e ORDER BY e) FROM jsonb_array_elements(activo->'organismos') e)
           AS organismos_mismo_contenido,
       anterior->'modalidades' = activo->'modalidades' AS modalidades_identicas,
       (SELECT count(*) FROM retiradas) AS familias_retiradas,
       (SELECT count(*) FROM incorporadas) AS familias_incorporadas,
       (SELECT count(*) FROM retiradas JOIN elegibles USING (value)) AS retiradas_con_eventos_publicados
FROM pares;
ROLLBACK;
\echo '=== FIN DE LA COMPARACIÓN ==='
SQL
} | docker exec -i -e PGCLIENTENCODING=UTF8 "$target" \
    env -u PGOPTIONS -u PGSERVICE -u PGHOSTADDR \
    psql -X -w -h /var/run/postgresql -p 5432 -U compradata_bootstrap -d compradata \
    -v ON_ERROR_STOP=1 --pset=pager=off > "$report"

printf 'Comparación completa: %s\n' "$report"
