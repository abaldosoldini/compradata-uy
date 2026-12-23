"""Generate additive, resumable SQL batches for 2025 events from compiled OCDS.
Existing procedures from newer releases win; existing rows are never overwritten.
Usage: python scripts/prepare_2025.py ARCHIVE.jsonl.gz --out data/processed/2025
"""
import argparse, collections, gzip, hashlib, json, math
from pathlib import Path
from functools import cache
from zoneinfo import ZoneInfo
from decimal import Decimal
from ocds_dates import iso_stamp
from prepare_2026 import literal, date, item

@cache
def local_zone():
    return ZoneInfo('America/Montevideo')


ORDER = ('organismos','proveedores','procedimientos','llamados','adjudicaciones','adjudicaciones_proveedores','llamados_items','adjudicaciones_items')
# Items use the original classification code; match the existing official catalog in SQL.
COLUMNS = {
'organismos':'id,nombre',
'proveedores':'id,nombre',
'procedimientos':'ocid,organismo_id,release_id,fecha_release',
'llamados':'ocid,id_fuente,titulo,descripcion,estado,modalidad,modalidad_detalle,fecha_inicio,fecha_fin,fecha_inicio_fuente,fecha_fin_fuente',
'adjudicaciones':'ocid,id_fuente,estado,fecha_adjudicacion,fecha_fuente',
'adjudicaciones_proveedores':'ocid,adjudicacion_id,proveedor_id',
'llamados_items':'ocid,ordinal,id_fuente,codigo_articulo_fuente,descripcion,cantidad,unidad',
'adjudicaciones_items':'ocid,adjudicacion_id,ordinal,id_fuente,codigo_articulo_fuente,descripcion,cantidad,unidad,precio_unitario,moneda'}
TYPES = {
'procedimientos':{ 'fecha_release':'timestamptz'},
'llamados':{'fecha_inicio':'timestamptz','fecha_fin':'timestamptz'},
'adjudicaciones':{'fecha_adjudicacion':'date'},
'llamados_items':{'ordinal':'integer','cantidad':'numeric'},
'adjudicaciones_items':{'ordinal':'integer','cantidad':'numeric','precio_unitario':'numeric'}}
def year(value, local=False):
    stamp = iso_stamp(value)
    if stamp is None:
        return None
    try:
        return stamp.astimezone(local_zone()).year if local else stamp.year
    except (OverflowError, ValueError):
        return None
def raw_item(i):
    c=(i.get('classification') or {}).get('id')
    return i.get('id'),str(c) if c is not None else None,i.get('description'),i.get('quantity'),(i.get('unit') or {}).get('name')
def records(r):
    o=r['ocid']; b=r.get('buyer') or {}; t=r.get('tender') or {}; p=t.get('tenderPeriod') or {}; start=p.get('startDate'); end=p.get('endDate')
    a=[a for a in r.get('awards') or [] if year(a.get('date'))==2025]
    call=bool(t and year(start,True)==2025)
    rows=collections.defaultdict(list)
    if not (call or a):return rows
    if b.get('id'):rows['organismos'].append((b['id'],b.get('name')))
    rows['procedimientos'].append((o,b.get('id') or None,r.get('id'),date(r.get('date'))))
    if call:
        rows['llamados'].append((o,t.get('id'),t.get('title'),t.get('description'),t.get('status'),t.get('procurementMethod'),t.get('procurementMethodDetails'),date(start),date(end),start,end))
        for j,i in enumerate(t.get('items') or [],1):rows['llamados_items'].append((o,j,*raw_item(i)))
    for a0 in a:
        aid=a0['id'];d=a0.get('date')
        rows['adjudicaciones'].append((o,aid,a0.get('status'),date(d,True),d))
        for s in a0.get('suppliers') or []:
            if s.get('id'):
                rows['proveedores'].append((s['id'],s.get('name')))
                rows['adjudicaciones_proveedores'].append((o,aid,s['id']))
        for j,i in enumerate(a0.get('items') or [],1):
            v=(i.get('unit') or {}).get('value') or {}
            rows['adjudicaciones_items'].append((o,aid,j,*raw_item(i),v.get('amount'),v.get('currency')))
    return rows

def sql(rows):
    out=["BEGIN; SET LOCAL statement_timeout='120s';"]
    for t in ORDER:
        vals=rows.get(t)
        if not vals:continue
        cols=COLUMNS[t].split(','); types=TYPES.get(t,{})
        if t in ('organismos','proveedores'):
            vals=list(dict((r[0],r) for r in vals).values())
        # Explicit casts prevent unknown-typed VALUES expressions (all-null columns).
        values=','.join('('+','.join(literal(x)+('::'+types[c] if c in types else ('::text' if j==0 else '')) for x,c in zip(r,cols))+')' for j,r in enumerate(vals))
        if t in ('organismos','proveedores','procedimientos'):
            out.append(f"INSERT INTO public.{t} ({COLUMNS[t]}) VALUES {values} ON CONFLICT DO NOTHING;")
        else:
            expr=','.join('v.'+c for c in cols); dest=COLUMNS[t]
            join="JOIN public.procedimientos p ON p.ocid=v.ocid AND p.fecha_release >= '2025-01-01' AND p.fecha_release < '2026-01-01'"
            if t.endswith('_items'):
                expr+=',c.codigo'; dest+=',catalogo_codigo'
                join+=" LEFT JOIN public.catalogo_articulos c ON c.codigo=v.codigo_articulo_fuente"
            out.append(f"INSERT INTO public.{t} ({dest}) SELECT {expr} FROM (VALUES {values}) v({COLUMNS[t]}) {join} ON CONFLICT DO NOTHING;")
    out.append('COMMIT;')
    return '\n'.join(out)

def main():
    p=argparse.ArgumentParser();p.add_argument('source');p.add_argument('--out',required=True);p.add_argument('--batch-size',type=int,default=350000);a=p.parse_args()
    out=Path(a.out);out.mkdir(parents=True,exist_ok=True)
    if any(out.glob('*.sql')):raise SystemExit('Use a new empty output directory')
    batch=collections.defaultdict(list);size=0;n=0;stats=collections.Counter();seen=set()
    def write():
        nonlocal batch,size,n
        if not batch:return
        n+=1;(out/f'{n:04}.sql').write_text(sql(batch),encoding='utf8');batch=collections.defaultdict(list);size=0
    with gzip.open(a.source,'rt',encoding='utf8') as f:
        for line in f:
            r=json.loads(line,parse_float=Decimal)
            if r['ocid'] in seen:raise ValueError('Duplicate OCID: '+r['ocid'])
            seen.add(r['ocid'])
            if year(r.get('date'))!=2025:raise ValueError('Unexpected release year')
            rows=records(r)
            for t,vs in rows.items():
                batch[t].extend(vs);stats[t]+=len(vs);size+=sum(len(str(x).encode('utf8')) for x in vs)
            if size>=a.batch_size:write()
    write()
    print(json.dumps({'source_releases':len(seen),'batches':n,'rows':stats,'sha256':hashlib.file_digest(open(a.source,'rb'),'sha256').hexdigest()},indent=2))
if __name__=='__main__':main()
