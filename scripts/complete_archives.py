"""Complemento aditivo de las descargas OCDS compiladas 2025 y 2026.

Genera SQL reanudable por transacciones; no modifica ni elimina eventos existentes.
Los grupos anuales ya reconciliados se omiten explícitamente solo si --skip-reconciled
se proporciona para la carga específica documentada. Fechas fuera de rango se
mantienen como texto fuente y NULL en el campo normalizado.
"""
import argparse, collections, gzip, hashlib, json
from pathlib import Path
from decimal import Decimal
from prepare_2025 import COLUMNS,TYPES,ORDER,raw_item,year
from prepare_2026 import literal,date

def norm_year(value,local=False):
    return year(value,local) if date(value) else None

def records(r,archive,skip,*,parse_date=date):
    oc=r['ocid']; buyer=r.get('buyer') or {}; t=r.get('tender') or {}; p=t.get('tenderPeriod') or {}
    sy=norm_year(p.get('startDate'),True) if skip else None
    awards=r.get('awards') or []
    proc_reconciled=skip and ((bool(t) and sy==archive) or any(norm_year(a.get('date'))==archive for a in awards))
    call=bool(t) and not (skip and sy==archive)
    include_awards=[a for a in awards if not (skip and norm_year(a.get('date'))==archive)]
    rows=collections.defaultdict(list)
    if skip and proc_reconciled and not call and not include_awards:
        return rows
    if buyer.get('id'): rows['organismos'].append((buyer['id'],buyer.get('name')))
    rows['procedimientos'].append((oc,buyer.get('id') or None,r.get('id'),parse_date(r.get('date'))))
    if call:
        start=p.get('startDate'); end=p.get('endDate')
        rows['llamados'].append((oc,t.get('id'),t.get('title'),t.get('description'),t.get('status'),t.get('procurementMethod'),t.get('procurementMethodDetails'),parse_date(start),parse_date(end),start,end))
        for j,i in enumerate(t.get('items') or [],1):
            rows['llamados_items'].append((oc,j,*raw_item(i)))
    for a in include_awards:
        aid=a['id'];d=a.get('date')
        rows['adjudicaciones'].append((oc,aid,a.get('status'),parse_date(d,True),d))
        for s in a.get('suppliers') or []:
            if s.get('id'):
                rows['proveedores'].append((s['id'],s.get('name')))
                rows['adjudicaciones_proveedores'].append((oc,aid,s['id']))
        for j,i in enumerate(a.get('items') or [],1):
            v=(i.get('unit') or {}).get('value') or {}
            rows['adjudicaciones_items'].append((oc,aid,j,*raw_item(i),v.get('amount'),v.get('currency')))
    return rows

def sql(rows):
    out=["BEGIN; SET LOCAL statement_timeout='120s';"]
    for table in ORDER:
        vals=rows.get(table)
        if not vals:continue
        cols=COLUMNS[table].split(',');types=TYPES.get(table,{})
        if table in ('organismos','proveedores','procedimientos'):
            vals=sorted({r[0]:r for r in vals}.values(),key=lambda r:str(r[0]))
        values=','.join('('+','.join(literal(x)+'::'+types.get(c,'text') for x,c in zip(r,cols))+')' for r in vals)
        if table.endswith('_items'):
            dest=COLUMNS[table]+',catalogo_codigo';expr=','.join('v.'+c for c in cols)+',c.codigo'
            out.append(f'INSERT INTO public.{table} ({dest}) SELECT {expr} FROM (VALUES {values}) v({COLUMNS[table]}) LEFT JOIN public.catalogo_articulos c ON c.codigo=v.codigo_articulo_fuente ON CONFLICT DO NOTHING;')
        else:out.append(f'INSERT INTO public.{table} ({COLUMNS[table]}) VALUES {values} ON CONFLICT DO NOTHING;')
    out.append('COMMIT;')
    return '\n'.join(out)

def main():
    p=argparse.ArgumentParser();p.add_argument('--2025',dest='a2025',required=True);p.add_argument('--2026',dest='a2026',required=True);p.add_argument('--out',required=True);p.add_argument('--skip-reconciled',action='store_true');args=p.parse_args()
    out=Path(args.out);out.mkdir(parents=True,exist_ok=True)
    if any(out.glob('*.sql')):raise ValueError('Use empty directory')
    stats=collections.Counter();seen=set()
    # Verify exact known procedure set before emitting delta mode.
    known={2025:'db25e9eca995f8e6d9d1eddd650ab293',2026:'0c2829222af1954f91ef9fdff44ef740'}
    batch=collections.defaultdict(list);n=0;size=0
    def flush():
        nonlocal batch,n,size
        if not batch:return
        n+=1
        q=sql(batch)
        if len(q.encode())>=1900000:raise ValueError('SQL batch exceeds safe maximum')
        (out/f'{n:04}.sql').write_text(q,encoding='utf-8')
        size=0;batch=collections.defaultdict(list)
    for yr,f in [(2025,args.a2025),(2026,args.a2026)]:
        recon=[]
        for line in gzip.open(f,'rt',encoding='utf-8'):
            r=json.loads(line,parse_float=Decimal);oc=r['ocid']
            if oc in seen:raise ValueError('Duplicate OCID between archives '+oc)
            seen.add(oc)
            if norm_year(r.get('date'))!=yr:raise ValueError('Archive release year mismatch')
            t=r.get('tender') or {}
            if (t and norm_year((t.get('tenderPeriod') or {}).get('startDate'),True)==yr) or any(norm_year(a.get('date'))==yr for a in r.get('awards') or []):
                recon.append(oc)
            rows=records(r,yr,args.skip_reconciled)
            for k,v in rows.items():
                batch[k].extend(v);stats[k]+=len(v);size+=sum(len(str(x).encode()) for x in v)
            if size>=740000:flush()
        if args.skip_reconciled and hashlib.md5(','.join(sorted(recon)).encode()).hexdigest()!=known[yr]:
            raise ValueError(f'{yr}: existing procedure cohort does not match source')
    flush()
    print(json.dumps({'archives':len(seen),'batches':n,'candidate_rows':stats}))
if __name__=='__main__':main()
