#!/usr/bin/env bash
# Carga inicial ordenada. No usar para sincronizar cambios de registros existentes.
set -euo pipefail
: "${DATABASE_URL:?Configurar DATABASE_URL en la sesión local, no en Git}"
case "$DATABASE_URL" in
  *yhkzeaendhiolwngrhim*) ;;
  *) echo "La URL no parece pertenecer a CompraData UY." >&2; exit 1;;
esac
dir="${1:-sql_batches}"
shopt -s nullglob
files=("$dir"/*.sql)
(( ${#files[@]} > 0 )) || { echo "No hay lotes SQL." >&2; exit 1; }
for file in "${files[@]}"; do
  echo "Cargando $(basename "$file")"
  PGDATABASE="$DATABASE_URL" PGSSLMODE=require psql -X --set ON_ERROR_STOP=1 --single-transaction --file "$file" >/dev/null
done
echo "Carga inicial finalizada; ejecutar controles SQL."
