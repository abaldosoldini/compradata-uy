"""SQL for the additive historical mode of the manual snapshot importer."""

KEYS = {
    'procedimientos': ('ocid',),
    'llamados': ('ocid',),
    'adjudicaciones': ('ocid', 'id_fuente'),
    'adjudicaciones_proveedores': ('ocid', 'adjudicacion_id', 'proveedor_id'),
    'llamados_items': ('ocid', 'id_fuente'),
    'adjudicaciones_items': ('ocid', 'adjudicacion_id', 'id_fuente'),
}
PARENTS = {
    'llamados': ('procedimientos', ('ocid',), ('ocid',)),
    'adjudicaciones': ('procedimientos', ('ocid',), ('ocid',)),
    'adjudicaciones_proveedores': ('adjudicaciones', ('ocid', 'id_fuente'), ('ocid', 'adjudicacion_id')),
    'llamados_items': ('llamados', ('ocid',), ('ocid',)),
    'adjudicaciones_items': ('adjudicaciones', ('ocid', 'id_fuente'), ('ocid', 'adjudicacion_id')),
}
NEW_ID_GUARDS = {
    'adjudicaciones': ('ocid',),
    'adjudicaciones_proveedores': ('ocid', 'adjudicacion_id'),
    'llamados_items': ('ocid',),
    'adjudicaciones_items': ('ocid', 'adjudicacion_id'),
}


def match(left, right, keys):
    return ' AND '.join(f'{left}.{k}={right}.{k}' for k in keys)


def historical_scope_sql():
    return """
CREATE TEMP TABLE historical_blocked AS
WITH years AS (SELECT inicio, fin FROM publicacion.periodos_activos),
calls AS (
    SELECT ocid FROM public.llamados JOIN snapshot_scope USING (ocid), years
    WHERE (fecha_inicio AT TIME ZONE 'America/Montevideo')::date >= inicio
      AND (fecha_inicio AT TIME ZONE 'America/Montevideo')::date < fin
    UNION
    SELECT ocid FROM incoming_llamados, years
    WHERE (fecha_inicio AT TIME ZONE 'America/Montevideo')::date >= inicio
      AND (fecha_inicio AT TIME ZONE 'America/Montevideo')::date < fin
),
awards AS (
    SELECT ocid FROM public.adjudicaciones JOIN snapshot_scope USING (ocid), years
    WHERE fecha_adjudicacion >= inicio AND fecha_adjudicacion < fin
    UNION
    SELECT ocid FROM incoming_adjudicaciones, years
    WHERE fecha_adjudicacion >= inicio AND fecha_adjudicacion < fin
)
SELECT ocid FROM calls UNION SELECT ocid FROM awards
UNION
SELECT ocid FROM incoming_procedimientos
WHERE (fecha_release AT TIME ZONE 'America/Montevideo')::date
      > (SELECT corte FROM indicadores.cache_corte_comparacion);
CREATE UNIQUE INDEX ON historical_blocked(ocid);
ANALYZE historical_blocked;
"""


def entity_plan_sql(table, hash_sql):
    keys = KEYS[table]
    key_sql = ','.join(keys)
    identity = ','.join('i.' + k for k in keys)
    junk = "'ordinal','catalogo_codigo','release_id','fecha_release'"
    ambiguous = 'false'
    if table.endswith('_items'):
        ambiguous = "nullif(btrim(i.id_fuente),'') IS NULL"
    guard = 'false'
    if table in NEW_ID_GUARDS:
        guard = (f'EXISTS (SELECT FROM public.{table} x WHERE '
                 f'{match("i", "x", NEW_ID_GUARDS[table])})')
    parent = 'false'
    if table in PARENTS:
        p, parent_keys, child_keys = PARENTS[table]
        join = ' AND '.join(f'p.{a}=i.{b}' for a, b in zip(parent_keys, child_keys, strict=True))
        parent = f"NOT EXISTS (SELECT FROM hist_{p} p WHERE {join} AND p.decision IN ('insertar','completar','conservar'))"
    interval = ''
    if table == 'llamados':
        interval = """WHEN patch ?| ARRAY['fecha_inicio','fecha_fin']
          AND ((saved||patch)->>'fecha_fin')::timestamptz < ((saved||patch)->>'fecha_inicio')::timestamptz
          THEN 'intervalo_conflictivo'"""
    return f"""
CREATE INDEX ON incoming_{table} ({key_sql});
ANALYZE incoming_{table};
CREATE TEMP TABLE hist_{table} AS
WITH source AS (
    SELECT i.*,count(*) OVER (PARTITION BY {key_sql}) AS source_count FROM incoming_{table} i
), evidence AS (
    SELECT {identity}, jsonb_build_array({identity}) AS entity_key,
           to_jsonb(i)-'source_count' AS incoming,
           o.saved, coalesce(o.matched,0) AS target_count,
           i.source_count, {ambiguous} AS no_identity,
           CASE WHEN o.saved IS NULL THEN {guard} ELSE false END AS new_key_ambiguous,
           {parent} AS parent_blocked
    FROM source i
    LEFT JOIN LATERAL (
        SELECT to_jsonb(x) AS saved, count(*) OVER () AS matched
        FROM public.{table} x WHERE {match('i', 'x', keys)} ORDER BY to_jsonb(x) LIMIT 1
    ) o ON true
    WHERE NOT EXISTS (SELECT FROM historical_blocked b WHERE b.ocid=i.ocid)
), fields AS (
    SELECT e.*, p.patch, p.conflicts
    FROM evidence e
    CROSS JOIN LATERAL (
       SELECT coalesce(jsonb_object_agg(k,v) FILTER
                 (WHERE e.saved->k IS NULL OR e.saved->k IN ('null','""')), '{{}}'::jsonb) AS patch,
              coalesce(jsonb_agg(jsonb_build_object('campo',k,'existente',e.saved->k,'entrante',v)
                      ORDER BY k) FILTER
                 (WHERE e.saved->k NOT IN ('null','""') AND e.saved->k<>v), '[]'::jsonb) AS conflicts
       FROM jsonb_each(e.incoming-ARRAY[{junk}]) f(k,v)
       WHERE v NOT IN ('null','""')
    ) p
), classified AS (
    SELECT *, CASE
        WHEN no_identity OR source_count<>1 OR target_count>1 THEN 'identidad_ambigua'
        WHEN parent_blocked THEN 'padre_pendiente'
        WHEN new_key_ambiguous THEN 'identidad_nueva_en_coleccion'
        WHEN saved IS NULL THEN 'insertar'
        WHEN conflicts<>'[]' THEN 'valores_distintos'
        {interval}
        WHEN patch<>'{{}}' THEN 'completar'
        ELSE 'conservar' END AS decision
    FROM fields
)
SELECT {key_sql},entity_key,decision,conflicts, {hash_sql('saved')} AS before_sha,
       {hash_sql('incoming')} AS incoming_sha,
       CASE WHEN decision='insertar' THEN incoming
            WHEN decision='completar' THEN saved||patch END AS merged
FROM classified;
CREATE INDEX ON hist_{table} ({key_sql});
ANALYZE hist_{table};
"""


def dimension_sql(table, owner, id_field):
    return f"""
CREATE TEMP TABLE hist_{table} AS
WITH candidates AS (
  SELECT DISTINCT merged->>'{id_field}' AS id FROM hist_{owner} WHERE merged IS NOT NULL
), incoming AS (
  SELECT n.id, CASE WHEN count(DISTINCT nullif(n.nombre,''))=1 THEN min(nullif(n.nombre,'')) END AS nombre,
         count(DISTINCT nullif(n.nombre,'')) AS names,
         jsonb_agg(DISTINCT n.nombre ORDER BY n.nombre) AS source_names
  FROM incoming_{table} n JOIN candidates c USING (id)
  GROUP BY n.id
)
SELECT i.id,i.nombre,CASE WHEN i.names>1 THEN 'dimension_ambigua'
    WHEN d.id IS NULL THEN 'insertar'
    WHEN i.nombre IS DISTINCT FROM d.nombre AND i.nombre IS NOT NULL THEN 'dimension_conservada'
    ELSE 'conservar' END AS decision,
    d.id IS NULL AS missing,d.nombre AS existing_name,i.source_names
FROM incoming i LEFT JOIN public.{table} d USING(id);
"""


def plan_sql(digest, year, unknown, connection, hash_sql, literal):
    tables = list(KEYS)
    decisions = ' UNION ALL '.join(
        f"SELECT '{t}' AS entity,entity_key,decision,conflicts,before_sha,incoming_sha,"
        f"{hash_sql('merged')} AS after_sha,ocid FROM hist_{t}" for t in tables
    )
    dimensions = ' UNION ALL '.join(
        f"SELECT '{t}',jsonb_build_array(h.id),h.decision,CASE WHEN h.decision IN "
        "('dimension_ambigua','dimension_conservada') THEN jsonb_build_array(jsonb_build_object("
        "'campo','nombre','existente',h.existing_name,'entrantes',h.source_names)) ELSE '[]'::jsonb END,"
        f"{hash_sql('to_jsonb(h.existing_name)')},{hash_sql('h.source_names')},"
        f"NULL,NULL FROM hist_{t} h" for t in ('organismos', 'proveedores')
    )
    sql = [historical_scope_sql(), *(entity_plan_sql(t, hash_sql) for t in tables),
           dimension_sql('organismos', 'procedimientos', 'organismo_id'),
           dimension_sql('proveedores', 'adjudicaciones_proveedores', 'proveedor_id')]
    identity = f'jsonb_build_array({connection},current_database(),inet_server_addr(),inet_server_port(),current_user)'
    evidence = hash_sql("jsonb_build_array(entity,entity_key,decision,conflicts,before_sha,incoming_sha,after_sha)")
    catalog = f"(SELECT string_agg({hash_sql('to_jsonb(c)')},'' ORDER BY codigo) FROM public.catalogo_articulos c)"
    bucket = f"left({hash_sql('entity_key')},2)"
    fingerprint = hash_sql(f"""jsonb_build_array('historico-v1',{identity},'{digest}',{hash_sql(catalog)},
      (SELECT string_agg(bucket_sha,'' ORDER BY bucket) FROM (
         SELECT {bucket} AS bucket,
                {hash_sql(f"string_agg({evidence},'' ORDER BY {evidence})")} AS bucket_sha
         FROM historical_decisions GROUP BY bucket
       ) grouped))""")
    sql.append(f"""
CREATE TEMP VIEW historical_decisions AS {decisions} UNION ALL {dimensions}
UNION ALL
SELECT 'procedimientos',jsonb_build_array(ocid),'periodo_publicado_o_corte_fuente','[]',NULL,NULL,NULL,ocid
FROM historical_blocked
UNION ALL
SELECT 'procedimientos',jsonb_build_array(ocid),'rechazado',jsonb_build_array(issue),NULL,NULL,NULL,ocid
FROM snapshot_scope WHERE issue IS NOT NULL;
CREATE TEMP TABLE snapshot_result AS
SELECT jsonb_build_object('archivo_sha256','{digest}','anio',{year},'modo','historico',
    'base',{identity},'plan_sha256',{fingerprint},
    'conteos',(SELECT coalesce(jsonb_object_agg(entity,counts),'{{}}') FROM (
        SELECT entity,jsonb_object_agg(decision,n) AS counts FROM (
            SELECT entity,decision,count(*) AS n FROM historical_decisions GROUP BY entity,decision
        ) x GROUP BY entity) y),
    'anomalias',(SELECT coalesce(sum(jsonb_array_length(body->'_source'->'anomalies')),0) FROM snapshot_input),
    'rechazos_sin_ocid',{literal(unknown)}::jsonb) AS report;
""")
    return ''.join(sql)


def source_sql(digest):
    return f"""INSERT INTO etl.historical_sources(file_sha256,ocid,source)
SELECT '{digest}',i.ocid,i.body->'_source' FROM snapshot_input i
JOIN snapshot_scope s USING (ocid) WHERE s.issue IS NULL AND i.body ? '_source';
"""


def write_sql(digest, year, filename, approval, columns, refresh, literal):
    sql = [f"""
DO $update$ BEGIN
 IF (SELECT report->>'plan_sha256' FROM snapshot_result) <> {literal(approval)} THEN
    RAISE EXCEPTION 'El archivo o el estado de la base cambiaron. Ejecutá --dry-run de nuevo.';
 END IF;
END $update$;
INSERT INTO etl.etl_runs(sha256,snapshot_year,source_file,plan_sha256,result)
SELECT '{digest}',{year},{literal(filename)},{literal(approval)},report FROM snapshot_result;
{source_sql(digest)}
INSERT INTO etl.historical_decisions
    (file_sha256,entity,entity_key,decision,conflicts,before_sha,incoming_sha,after_sha)
SELECT '{digest}',entity,entity_key,decision,conflicts,before_sha,incoming_sha,after_sha
FROM historical_decisions WHERE decision<>'conservar';
"""]
    for table in ('organismos', 'proveedores'):
        sql.append(f"""INSERT INTO public.{table}(id,nombre)
SELECT id,nombre FROM hist_{table} WHERE missing;
""")
    for table, keys in KEYS.items():
        cols = columns[table].split(',')
        items = table.endswith('_items')
        if items:
            cols.append('catalogo_codigo')
        val = ['n.'+c for c in cols]
        if items:
            val[-1] = 'coalesce(n.catalogo_codigo,c.codigo)'
        join = ' LEFT JOIN public.catalogo_articulos c ON c.codigo=n.codigo_articulo_fuente' if items else ''
        source = f"hist_{table} h CROSS JOIN LATERAL jsonb_populate_record(NULL::public.{table},h.merged) n{join}"
        sql.append(f"""INSERT INTO public.{table} ({','.join(cols)})
SELECT {','.join(val)} FROM {source} WHERE h.decision='insertar';
""")
        updates = [(c, v) for c, v in zip(cols, val, strict=True) if c not in keys and c != 'ordinal']
        if updates:
            sql.append(f"""UPDATE public.{table} d SET {','.join(f'{c}={v}' for c,v in updates)}
FROM {source} WHERE h.decision='completar' AND {match('d','h',keys)};
""")
        excluded = "-'catalogo_codigo'" if items else ''
        sql.append(f"""
DO $update$ BEGIN
 IF EXISTS (
    SELECT FROM hist_{table} h
    LEFT JOIN public.{table} d ON {match('d','h',keys)}
    WHERE h.merged IS NOT NULL
      AND (to_jsonb(d){excluded}) IS DISTINCT FROM (h.merged{excluded})
 ) THEN
    RAISE EXCEPTION 'Validación posterior: {table} difiere del plan histórico';
 END IF;
END $update$;
""")
    sql.append(f"""
SELECT {literal(refresh)} WHERE EXISTS (
    SELECT FROM historical_decisions WHERE ocid IS NOT NULL AND decision IN ('insertar','completar')
) \\gexec
SELECT result || jsonb_build_object('estado','aplicado','fecha_archivo',(finished_at AT TIME ZONE 'UTC')::date)
 FROM etl.etl_runs WHERE sha256='{digest}';
COMMIT;
""")
    return ''.join(sql)
