"""Importación manual de snapshots OCDS compilados, con aprobación por simulación."""

import argparse
from datetime import datetime, timezone
from decimal import Decimal
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import historical_reconcile

from complete_archives import records
from ocds_dates import event_ceiling, event_date, iso_stamp, snapshot_year
from prepare_2025 import COLUMNS, ORDER


ROOT = Path(__file__).resolve().parents[1]
TABLES = ORDER[2:]
KEYS = historical_reconcile.KEYS
OCID = re.compile(r'ocds-yfs5dr-[ai]?[0-9]+\Z')
SNAPSHOT_FILE = re.compile(r'\.jsonl(?:\s*\(\d+\))?(?:\.gz)?\Z', re.IGNORECASE)


def file_sha(path):
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest()


def sql_text(value):
    return "convert_from(decode('" + value.encode().hex() + "','hex'),'UTF8')"


def json_value(value):
    """Serializa Decimal sin convertirlo en float ni alterar el tipo en JSON."""
    if isinstance(value, Decimal):
        if not value.is_finite():
            raise ValueError('Importe no finito')
        return str(value)
    if isinstance(value, dict):
        return '{' + ','.join(json_value(key) + ':' + json_value(item) for key, item in value.items()) + '}'
    if isinstance(value, (tuple, list)):
        return '[' + ','.join(map(json_value, value)) + ']'
    if isinstance(value, str) and '\x00' in value:
        raise ValueError('Texto con carácter NUL')
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(',', ':'))


def release_year(doc):
    return snapshot_year(doc.get('date'))


def normalize_dates(doc, rows, maximum, anomalies):
    def event(row, entity, field, source_field, *, civil=False):
        value = row[source_field]
        normalized, reason = event_date(value, civil, max_year=maximum, require_zone=not civil)
        row[field] = normalized
        if reason:
            anomalies.append({'entity': entity, 'id': row['id_fuente'], 'field': source_field,
                              'value': value, 'reason': reason, 'severity': 'exclusion'})
        if not civil:
            return iso_stamp(normalized)
        return normalized

    release = iso_stamp(doc['date'])
    for row in rows['llamados']:
        start = event(row, 'llamados', 'fecha_inicio', 'fecha_inicio_fuente')
        end = event(row, 'llamados', 'fecha_fin', 'fecha_fin_fuente')
        if start and end and end < start:
            anomalies.append({'entity': 'llamados', 'id': row['id_fuente'], 'field': 'fecha_fin_fuente',
                              'value': row['fecha_fin_fuente'], 'reason': 'cierre_anterior_al_inicio',
                              'severity': 'advertencia'})
    for row in rows['adjudicaciones']:
        award_day = event(row, 'adjudicaciones', 'fecha_adjudicacion', 'fecha_fuente', civil=True)
        if award_day and award_day > release.date().isoformat():
            anomalies.append({'entity': 'adjudicaciones', 'id': row['id_fuente'], 'field': 'fecha_fuente',
                              'value': row['fecha_fuente'], 'reason': 'adjudicacion_posterior_al_release',
                              'severity': 'advertencia'})


def normalized(doc, *, year=None):
    if doc.get('tag') != ['compiled'] or not isinstance(doc.get('id'), str) or not doc['id']:
        raise ValueError('Se requiere un release compilado identificado')
    if not isinstance(doc.get('ocid'), str) or not OCID.fullmatch(doc['ocid']):
        raise ValueError('OCID ARCE inválido')
    if doc.get('tender') is not None and not isinstance(doc['tender'], dict):
        raise ValueError('Llamado inválido')
    if doc.get('awards') is not None and not isinstance(doc['awards'], list):
        raise ValueError('Adjudicaciones inválidas')
    awards = doc.get('awards') or []
    if any(not isinstance(a, dict) or not isinstance(a.get('id'), (str, int)) or not str(a['id']) for a in awards):
        raise ValueError('Adjudicación sin ID')
    if len({str(a['id']) for a in awards}) != len(awards):
        raise ValueError('ID de adjudicación duplicado')
    for group in [doc.get('tender') or {}, *awards]:
        for field in ('items', 'suppliers'):
            members = group.get(field)
            if members is not None and (not isinstance(members, list) or any(not isinstance(row, dict) for row in members)):
                raise ValueError(f'Lista inválida: {field}')
    anomalies = []
    clean_awards = []
    for award in awards:
        suppliers = award.get('suppliers') or []
        valid = [s for s in suppliers if type(s.get('id')) in (str, int) and str(s['id']).strip()]
        if len(valid) != len(suppliers):
            anomalies.append({'entity': 'adjudicaciones', 'id': award['id'], 'field': 'suppliers',
                              'value': [s for s in suppliers if s not in valid],
                              'reason': 'proveedor_sin_identificador', 'severity': 'advertencia'})
            award = dict(award, suppliers=valid)
        clean_awards.append(award)
    year = release_year(doc) if year is None else year
    # Las fechas de evento se validan por separado para mantener sus campos fuente.
    rows = records(dict(doc, awards=clean_awards), None, False, parse_date=lambda *_: None)
    rows['adjudicaciones_proveedores'] = list(dict.fromkeys(rows['adjudicaciones_proveedores']))
    payload = {table: [dict(zip(COLUMNS[table].split(','), row, strict=True)) for row in rows.get(table, ())]
               for table in ORDER}
    payload['procedimientos'][0]['fecha_release'] = iso_stamp(doc['date']).isoformat()
    normalize_dates(doc, payload, event_ceiling(year), anomalies)
    payload['_source'] = {'release_date': doc['date'], 'release_id': doc['id'], 'anomalies': anomalies}
    return payload


def copy_field(value):
    return value.replace('\\', '\\\\').replace('\t', '\\t').replace('\r', '\\r').replace('\n', '\\n')


def read_snapshot(path, stream):
    """Escribe el COPY temporal y emite las anomalías sin OCID por línea."""
    opener = gzip.open if path.name.lower().endswith('.gz') else open
    years = set()
    unknown = []
    seen = set()
    count = 0
    stream.write('COPY snapshot_input (ocid, body, issue) FROM STDIN;\n')
    with opener(path, 'rb') as source:
        for number, line in enumerate(source, 1):
            ocid = None
            try:
                doc = json.loads(line, parse_float=Decimal)
                if not isinstance(doc, dict):
                    raise ValueError('Se requiere un objeto JSON por línea')
                ocid = doc.get('ocid')
                if not isinstance(ocid, str) or not OCID.fullmatch(ocid):
                    raise ValueError('OCID ARCE inválido')
                if ocid in seen:
                    raise ValueError('OCID duplicado en el archivo')
                seen.add(ocid)
                year = release_year(doc)
                years.add(year)
                payload = json_value(normalized(doc, year=year))
            except (ValueError, KeyError, TypeError, AttributeError, OverflowError) as error:
                if isinstance(ocid, str) and OCID.fullmatch(ocid):
                    stream.write(f'{ocid}\t\\N\t{copy_field(str(error))}\n')
                else:
                    unknown.append({'linea': number, 'motivo': str(error)})
                continue
            count += 1
            stream.write(f'{ocid}\t{copy_field(payload)}\t\\N\n')
    stream.write('\\.\n')
    if len(years) != 1 or not count:
        raise ValueError('El archivo debe contener releases válidos de un único año UTC')
    year, = years
    named_years = {int(s) for s in re.findall(r'(?<!\d)(20\d{2})(?!\d)', path.name)}
    if len(named_years) == 1 and year not in named_years:
        raise ValueError('El año del nombre no coincide con el año de los releases')
    return year, unknown


class Postgres:
    def __init__(self):
        if not os.getenv('PGSERVICE') and not (os.getenv('PGHOST') and os.getenv('PGDATABASE')):
            raise ValueError('Configurá PGSERVICE o PGHOST y PGDATABASE antes de conectar')
        self.command = [os.getenv('COMPRADATA_PSQL', 'psql'), '-XqAtw', '-v', 'ON_ERROR_STOP=1']
        self.env = dict(os.environ, PGCLIENTENCODING='UTF8')

    def run(self, stream):
        stream.seek(0)
        result = subprocess.run(self.command, stdin=stream, capture_output=True, encoding='utf-8',
                                env=self.env, timeout=900)
        if result.returncode:
            message = next((line for line in result.stderr.splitlines() if 'ERROR:' in line), '')
            raise ValueError(message or 'Falló PostgreSQL. Verificá conexión, permisos y versión de psql.')
        return [json.loads(line) for line in result.stdout.splitlines() if line.strip()]

    def query(self, script):
        with tempfile.TemporaryFile(mode='w+', encoding='utf-8', newline='\n') as stream:
            stream.write(script)
            stream.flush()
            return self.run(stream)

    def ledger(self, digest=None):
        where = f"WHERE sha256='{digest}'" if digest else 'ORDER BY finished_at DESC LIMIT 10'
        statement = ('SELECT row_to_json(x) FROM (SELECT sha256,snapshot_year,source_file,'
                     f'finished_at,result FROM etl.etl_runs {where}) x;')
        return self.query(f"SELECT {sql_text(statement)} WHERE to_regclass('etl.etl_runs') IS NOT NULL \\gexec\n")


def digest_sql(expression):
    return f"encode(sha256(convert_to(({expression})::text,'UTF8')),'hex')"


def staging_sql(year, historical=False):
    existing = '' if historical else f"""UNION ALL
SELECT p.ocid, NULL FROM public.procedimientos p
WHERE p.fecha_release >= make_timestamptz({year},1,1,0,0,0,'UTC')
  AND p.fecha_release < make_timestamptz({year + 1},1,1,0,0,0,'UTC')
  AND NOT EXISTS (SELECT FROM snapshot_input i WHERE i.ocid=p.ocid)"""
    chunks = [f"""
CREATE TEMP TABLE snapshot_scope AS
SELECT ocid, min(issue) AS issue FROM snapshot_input GROUP BY ocid
{existing};
CREATE UNIQUE INDEX ON snapshot_scope(ocid);
CREATE INDEX ON snapshot_input(ocid);
ANALYZE snapshot_input;
ANALYZE snapshot_scope;
"""]
    for table in ORDER:
        cols = COLUMNS[table]
        chunks.append(f"""
CREATE TEMP TABLE incoming_{table} AS
SELECT {','.join('r.' + col for col in cols.split(','))}
FROM snapshot_input i JOIN snapshot_scope s USING (ocid)
CROSS JOIN LATERAL jsonb_populate_recordset(NULL::public.{table},i.body->'{table}') r
WHERE s.issue IS NULL;
""")
    return ''.join(chunks)


def documents_sql(prefix, scope='snapshot_scope'):
    tables = []
    for table in TABLES:
        rows = f'(to_jsonb(t) - ARRAY[\'ordinal\',\'catalogo_codigo\'])' if table.endswith('_items') else 'to_jsonb(t)'
        if table.endswith('_items'):
            rows = f"({rows} || jsonb_build_object('moneda',NULLIF(btrim(t.moneda),'')))" if table == 'adjudicaciones_items' else rows
        tables.append(f"SELECT t.ocid, '{table}' AS entity, jsonb_agg({rows} ORDER BY {rows}) AS rows "
                      f"FROM {prefix}{table} t JOIN {scope} s USING (ocid) GROUP BY t.ocid")
    return "SELECT ocid,jsonb_object_agg(entity,rows) AS body FROM (" + ' UNION ALL '.join(tables) + ') d GROUP BY ocid'


def protection_sql():
    """Exige una contraparte por clave y conserva valores previos ante omisiones."""
    conditions = []
    for table, keys in KEYS.items():
        match = ' AND '.join(f'n.row->\'{k}\' IS NOT DISTINCT FROM o.row->\'{k}\'' for k in keys)
        ambiguous = ''
        if table.endswith('_items'):
            identity = ','.join(f"n.row->'{key}'" for key in keys)
            ambiguous = (f"OR EXISTS (SELECT 1 FROM jsonb_array_elements(n.body->'{table}') n(row) "
                         f"GROUP BY {identity} HAVING count(*)>1 "
                         "OR bool_or(NULLIF(n.row->>'id_fuente','') IS NULL))")
        conditions.append(f"""((o.body->'{table}') IS DISTINCT FROM (n.body->'{table}') AND (
EXISTS (SELECT 1 FROM jsonb_array_elements(o.body->'{table}') o(row)
        WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(n.body->'{table}') n(row)
            WHERE {match} AND NOT EXISTS (
                SELECT 1 FROM jsonb_each(o.row) f(key,val)
                WHERE f.key NOT IN ('fecha_release','release_id') AND f.val NOT IN ('null','\"\"')
                  AND (n.row->f.key IS NULL OR n.row->f.key IN ('null','\"\"'))))) {ambiguous}))""")
    return ' OR '.join(conditions)


def plan_sql(digest, year, unknown):
    connection = sql_text(os.getenv('PGSERVICE') or os.environ['PGHOST'])
    identity = f'jsonb_build_array({connection},current_database(),inet_server_addr(),inet_server_port(),current_user)'
    catalog = "(SELECT string_agg(" + digest_sql('to_jsonb(c)') + ",'' ORDER BY codigo) FROM public.catalogo_articulos c)"
    plan_digest = digest_sql(f"jsonb_build_array({identity},'{digest}',{digest_sql(catalog)},"
                             f"string_agg({digest_sql('jsonb_build_array(ocid,classification,reason,before_sha,after_sha)')},'' ORDER BY ocid))")
    return f"""
CREATE TEMP TABLE snapshot_plan AS
WITH old AS ({documents_sql('public.')}), new AS ({documents_sql('incoming_')}),
evidence AS (
SELECT s.ocid,o.body AS old,n.body AS new, CASE
 WHEN s.issue IS NOT NULL THEN s.issue
 WHEN n.body IS NULL OR o.body IS NULL OR o.body=n.body THEN NULL
 WHEN (n.body->'procedimientos'->0->>'fecha_release')::timestamptz
      <= (o.body->'procedimientos'->0->>'fecha_release')::timestamptz
      OR o.body->'procedimientos'->0->>'fecha_release' IS NULL THEN 'Sin fecha de actualización estrictamente posterior verificable'
 WHEN {protection_sql()} THEN 'Información anterior omitida, vínculo ausente o identidad de ítem ambigua'
END AS reason
FROM snapshot_scope s LEFT JOIN old o USING(ocid) LEFT JOIN new n USING(ocid))
SELECT ocid, CASE WHEN reason IS NOT NULL THEN 'rechazado' WHEN new IS NULL THEN 'ausente'
 WHEN old IS NULL THEN 'nuevo' WHEN old=new THEN 'sin_cambios' ELSE 'modificado' END AS classification,
 reason, {digest_sql('old')} AS before_sha, {digest_sql('new')} AS after_sha FROM evidence;
CREATE UNIQUE INDEX ON snapshot_plan(ocid);
ANALYZE snapshot_plan;
CREATE TEMP TABLE snapshot_result AS
SELECT jsonb_build_object('archivo_sha256','{digest}','anio',{year},
 'base',{identity}, 'plan_sha256',{plan_digest},
 'conteos',(SELECT jsonb_object_agg(classification,n) FROM (SELECT classification,count(*) n FROM snapshot_plan GROUP BY classification) q),
 'anomalias',(SELECT coalesce(sum(jsonb_array_length(body->'_source'->'anomalies')),0) FROM snapshot_input),
 'rechazos_sin_ocid',{sql_text(json_value(unknown))}::jsonb) AS report FROM snapshot_plan;
"""


def refresh_sql():
    refresh = (ROOT / 'sql/refresh_indicadores.sql').read_text(encoding='utf-8')
    refresh = '\n'.join(line for line in refresh.splitlines() if line.startswith('REFRESH MATERIALIZED VIEW '))
    if not refresh:
        raise ValueError('No se encontraron vistas para refrescar')
    return refresh


def write_sql(digest, year, filename, approved):
    ledger = (ROOT / 'sql/etl_runs.sql').read_text(encoding='utf-8')
    refresh = refresh_sql()
    chunks = [f"""
DO $update$ BEGIN
 IF (SELECT report->>'plan_sha256' FROM snapshot_result) <> {sql_text(approved)} THEN
   RAISE EXCEPTION 'El archivo o el estado de la base cambiaron. Ejecutá --dry-run de nuevo.';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM snapshot_plan WHERE classification IN ('nuevo','modificado','sin_cambios')) THEN
   RAISE EXCEPTION 'Ningún procedimiento del archivo pasó la validación';
 END IF;
END $update$;
SELECT {sql_text(ledger)} WHERE to_regclass('etl.etl_runs') IS NULL OR to_regclass('etl.etl_changes') IS NULL \\gexec
INSERT INTO etl.etl_runs(sha256,snapshot_year,source_file,plan_sha256,result)
SELECT '{digest}',{year},{sql_text(filename)},{sql_text(approved)},report FROM snapshot_result;
SELECT {sql_text(historical_reconcile.source_sql(digest))}
 WHERE to_regclass('etl.historical_sources') IS NOT NULL \\gexec
INSERT INTO etl.etl_changes
SELECT '{digest}',ocid,classification,reason,before_sha,after_sha
FROM snapshot_plan WHERE classification <> 'sin_cambios';
CREATE TEMP TABLE changed AS SELECT ocid FROM snapshot_plan WHERE classification IN ('nuevo','modificado');
CREATE UNIQUE INDEX ON changed(ocid);
ANALYZE changed;
"""]
    for table in ('organismos', 'proveedores'):
        chunks.append(f"""INSERT INTO public.{table}(id,nombre)
SELECT r.id,min(r.nombre) FROM snapshot_input i JOIN changed c USING(ocid)
CROSS JOIN LATERAL jsonb_populate_recordset(NULL::public.{table}, i.body->'{table}') r
GROUP BY r.id ON CONFLICT (id) DO NOTHING;\n""")
    for table in reversed(TABLES[2:]):
        chunks.append(f'DELETE FROM public.{table} t USING changed c WHERE t.ocid=c.ocid;\n')
    for table in TABLES:
        cols = COLUMNS[table].split(',')
        col_sql = ','.join(cols)
        values = ','.join('i.' + col for col in cols)
        join = ''
        conflict = ''
        if table.endswith('_items'):
            col_sql += ',catalogo_codigo'
            values += ',catalog.codigo'
            join = ' LEFT JOIN public.catalogo_articulos catalog ON catalog.codigo=i.codigo_articulo_fuente'
        if table in ('procedimientos', 'llamados'):
            conflict = ' ON CONFLICT (ocid) DO UPDATE SET ' + ','.join(f'{c}=excluded.{c}' for c in cols[1:])
        if table == 'adjudicaciones_proveedores':
            values = 'DISTINCT ' + values
        chunks.append(f'INSERT INTO public.{table} ({col_sql}) SELECT {values} FROM incoming_{table} i '
                      f'JOIN changed c USING(ocid){join}{conflict};\n')
    chunks.append(f"""
CREATE TEMP TABLE applied AS SELECT ocid,{digest_sql('body')} AS content_sha FROM ({documents_sql('public.', 'changed')}) d;
CREATE UNIQUE INDEX ON applied(ocid);
ANALYZE applied;
DO $update$ BEGIN
 IF EXISTS (SELECT 1 FROM changed c JOIN snapshot_plan p USING(ocid)
   LEFT JOIN applied a USING(ocid) WHERE a.content_sha IS DISTINCT FROM p.after_sha) THEN
   RAISE EXCEPTION 'Validación posterior: el contenido guardado difiere del plan';
 END IF;
END $update$;
SELECT {sql_text(refresh)} WHERE EXISTS (SELECT 1 FROM changed) \\gexec
UPDATE etl.etl_runs SET result = result || jsonb_build_object('validacion_ocid', (SELECT count(*) FROM applied))
 WHERE sha256='{digest}';
SELECT result || jsonb_build_object('estado','aplicado','fecha_archivo',(finished_at AT TIME ZONE 'UTC')::date)
 FROM etl.etl_runs WHERE sha256='{digest}';
COMMIT;
""")
    return ''.join(chunks)


def process(db, path, digest, approved=None, *, historical=False):
    with tempfile.TemporaryFile(mode='w+', encoding='utf-8', newline='\n') as stream:
        stream.write("BEGIN ISOLATION LEVEL REPEATABLE READ;\nSET LOCAL TIME ZONE 'UTC';\n")
        if historical:
            stream.write("SET LOCAL work_mem='4MB';\nSET LOCAL max_parallel_workers_per_gather=0;\n"
                         "SET LOCAL statement_timeout='600s';\n")
        if approved:
            stream.write("SET LOCAL lock_timeout='15s';\n"
                         'LOCK TABLE ' + ','.join('public.' + t for t in (*ORDER, 'catalogo_articulos')) +
                         ' IN SHARE ROW EXCLUSIVE MODE;\n'
                         "DO $update$ BEGIN IF NOT pg_try_advisory_xact_lock(496843206) THEN "
                         "RAISE EXCEPTION 'Otra actualización está en ejecución'; END IF; END $update$;\n")
        stream.write('CREATE TEMP TABLE snapshot_input (ocid text, body jsonb, issue text);\n')
        year, unknown = read_snapshot(path, stream)
        if file_sha(path) != digest:
            raise ValueError('El archivo cambió durante la lectura')
        if year <= 2023 and not historical:
            raise ValueError('Los snapshots hasta 2023 requieren --historical')
        stream.write(staging_sql(year, historical))
        if historical:
            stream.write("""DO $update$ BEGIN
 IF to_regclass('etl.historical_sources') IS NULL OR to_regclass('etl.historical_decisions') IS NULL THEN
   RAISE EXCEPTION 'La reconciliación histórica requiere la migración 003';
 END IF;
END $update$;
""")
            connection = sql_text(os.getenv('PGSERVICE') or os.environ['PGHOST'])
            stream.write(historical_reconcile.plan_sql(digest, year, unknown, connection, digest_sql,
                                                       lambda value: sql_text(json_value(value))))
        else:
            stream.write(plan_sql(digest, year, unknown))
        if approved:
            if historical:
                stream.write(historical_reconcile.write_sql(digest, year, path.name, approved, COLUMNS,
                                                           refresh_sql(), sql_text))
            else:
                stream.write(write_sql(digest, year, path.name, approved))
        else:
            stream.write("SELECT report || jsonb_build_object('estado','simulado') FROM snapshot_result;\n")
            if historical:
                stream.write("""SELECT jsonb_build_object('muestra',true,'entidad',entity,'clave',entity_key,
 'decision',decision,'campos',conflicts) FROM historical_decisions
WHERE decision NOT IN ('insertar','conservar') ORDER BY entity,entity_key,decision LIMIT 1000;
""")
            else:
                stream.write("SELECT jsonb_build_object('ocid',ocid,'clase',classification,'motivo',reason,"
                             "'antes',before_sha,'despues',after_sha) FROM snapshot_plan "
                             "WHERE classification IN ('rechazado','modificado','ausente') ORDER BY ocid;\n")
            stream.write("""SELECT jsonb_build_object('muestra_anomalia',true,'ocid',ocid,'fuente',body->'_source')
FROM snapshot_input WHERE jsonb_array_length(body->'_source'->'anomalies')>0 ORDER BY ocid LIMIT 100;
""")
            stream.write('ROLLBACK;\n')
        stream.flush()
        report, *details = db.run(stream)
    if details:
        report['detalle'] = details
    return report


def save_report(folder, filename, report):
    with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=folder, delete=False) as temp:
        name = Path(temp.name)
        json.dump(report, temp, ensure_ascii=False, indent=2)
        temp.write('\n')
    name.replace(folder / filename)


def archive(path, folder, digest, year, day):
    target = folder / str(year) / day / f'{digest}-{path.name}'
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists() and file_sha(target) != digest:
        raise ValueError('El destino de archivo ya existe con otro contenido')
    try:
        if file_sha(path) != digest:
            raise ValueError('La base confirmó la carga. El archivo de entrada cambió y queda pendiente de archivar.')
        path.replace(target)
    except FileNotFoundError:
        if not target.is_file() or file_sha(target) != digest:
            raise
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    for option in ('dry-run', 'apply', 'status'):
        mode.add_argument('--' + option, action='store_true')
    parser.add_argument('--data-dir', type=Path, default=ROOT / 'data', help='Directorio local de datos (opcional)')
    parser.add_argument('--file', help='Nombre de un archivo específico en incoming')
    parser.add_argument('--historical', action='store_true', help='Reconciliación histórica aditiva por entidad')
    args = parser.parse_args()
    if args.historical and not args.status and not args.file:
        parser.error('--historical requiere --file para procesar un archivo por lote')
    incoming, archived, reports = (args.data_dir / item for item in ('incoming', 'archive', 'reports'))
    for directory in (incoming, archived, reports):
        directory.mkdir(parents=True, exist_ok=True)
    files = sorted(p for p in incoming.iterdir() if p.is_file() and not p.is_symlink()
                   and SNAPSHOT_FILE.search(p.name) and (not args.file or args.file == p.name))
    if args.status:
        result = {'pendientes': [p.name for p in files], 'informes': sorted(p.name for p in reports.glob('*.json'))}
        if os.getenv('PGSERVICE') or (os.getenv('PGHOST') and os.getenv('PGDATABASE')):
            result['ejecuciones'] = Postgres().ledger()
        print(json_value(result))
        return 0
    if not files:
        print(json_value({'estado': 'sin_archivos', 'pendientes': []}))
        return 0
    db = Postgres()
    failed = False
    for path in files:
        digest = ''
        captured = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
        try:
            digest = file_sha(path)
            old = db.ledger(digest)
            prefix = 'plan-historico' if args.historical else 'plan'
            plan = reports / f'{prefix}-{digest}.json'
            if old:
                run = old[0]
                report = {'estado': 'ya_procesado', 'archivo_sha256': digest, 'modificaciones': 0,
                          'modo_original': run['result'].get('modo', 'snapshot')}
                if args.apply:
                    day = datetime.fromisoformat(run['finished_at']).astimezone(timezone.utc).date().isoformat()
                    report['archivo'] = str(archive(path, archived, digest, run['snapshot_year'], day))
            elif args.dry_run:
                report = process(db, path, digest, historical=args.historical)
                save_report(reports, plan.name, report)
            else:
                if not plan.is_file():
                    raise ValueError('Falta la simulación para esta huella. Ejecutá --dry-run primero.')
                approval = json.loads(plan.read_text(encoding='utf-8'))
                report = process(db, path, digest, approval['plan_sha256'], historical=args.historical)
                report['archivo'] = str(archive(path, archived, digest, report['anio'], report['fecha_archivo']))
            save_report(reports, f'{captured}-{digest[:12]}.json', report)
            print(json_value({k: v for k, v in report.items() if k != 'detalle'}))
        except (ValueError, OSError, KeyError, EOFError, subprocess.SubprocessError) as error:
            failed = True
            report = {'estado': 'error', 'entrada': path.name, 'archivo_sha256': digest, 'motivo': str(error)}
            save_report(reports, f'{captured}-error.json', report)
            print(json_value(report))
    return int(failed)


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(json_value({'estado': 'error', 'motivo': str(error)}))
        sys.exit(1)
