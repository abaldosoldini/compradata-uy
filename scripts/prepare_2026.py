"""Generate ordered SQL batches from the ARCE 2026 compiled release archive."""
import argparse, json, re, sqlite3, tarfile, collections
from datetime import datetime
from decimal import Decimal
from pathlib import Path

TABLES = {'FAMILIA':'familias','SUBFAMILIA':'subflias','CLASE':'clases','SUBCLASE':'subclases','ART_SERV_OBRA':'art_serv_obra'}
ORDER = ['organismos','proveedores','catalogo_articulos','procedimientos','llamados','adjudicaciones','adjudicaciones_proveedores','llamados_items','adjudicaciones_items']

def catalog(path):
    db=sqlite3.connect(':memory:')
    with tarfile.open(path) as tar:
        def read(n): return tar.extractfile(n+'.sql').read().decode('latin-1')
        db.executescript(read('crear_tablas_catalogo'))
        for name,table in TABLES.items():
            for chunk in re.split(r'(?im)(?=^insert into '+table+r'\s*\()',read(name)):
                if chunk.strip(): db.execute(re.sub(r"\bdate\s+('[0-9-]+')",r'\1',chunk.strip().replace("\\'","''"),flags=re.I))
    return {str(r[0]):(str(r[0]),*r[1:]) for r in db.execute('''select a.cod,a.descripcion,f.cod,f.descripcion,s.cod,s.descripcion,c.cod,c.descripcion,u.cod,u.descripcion
    from art_serv_obra a join familias f on a.fami_cod=f.cod
    join subflias s on a.fami_cod=s.fami_cod and a.subf_cod=s.cod
    join clases c on a.fami_cod=c.fami_cod and a.subf_cod=c.subf_cod and a.clas_cod=c.cod
    join subclases u on a.fami_cod=u.fami_cod and a.subf_cod=u.subf_cod and a.clas_cod=u.clas_cod and a.subc_cod=u.cod''')}

def literal(v):
    if v is None:return 'NULL'
    if isinstance(v,(int,Decimal)):return str(v) if not isinstance(v,Decimal) or v.is_finite() else 'NULL'
    return "'"+str(v).replace('\x00','').replace("'","''")+"'"

def date(v,only_date=False,*,max_year=2027):
    try:
        d=datetime.fromisoformat(v.replace('Z','+00:00'))
        if d.year<2017 or (max_year is not None and d.year>max_year):return None
        return d.date().isoformat() if only_date else d.isoformat()
    except (ValueError,TypeError,AttributeError):return None

def code(v):return str(v) if v is not None else None

def item(i,cat):
    c=code((i.get('classification') or {}).get('id'))
    u=i.get('unit') or {}
    return (i.get('id'),c,c if c in cat else None,i.get('description'),i.get('quantity'),u.get('name'))

def generate(source,cat):
    for line in source:
        r=json.loads(line,parse_float=Decimal);o=r['ocid'];b=r.get('buyer') or {};t=r.get('tender') or {}
        rows=collections.defaultdict(list)
        if b.get('id'):rows['organismos'].append((b['id'],b.get('name')))
        rows['procedimientos'].append((o,b.get('id') or None,r.get('id'),date(r.get('date'))))
        if t:
            p=t.get('tenderPeriod') or {};start=p.get('startDate');end=p.get('endDate')
            rows['llamados'].append((o,t.get('id'),t.get('title'),t.get('description'),t.get('status'),t.get('procurementMethod'),t.get('procurementMethodDetails'),date(start),date(end),start,end))
            for j,i in enumerate(t.get('items') or [],1):rows['llamados_items'].append((o,j,*item(i,cat)))
        for a in r.get('awards') or []:
            aid=a['id'];d=a.get('date')
            rows['adjudicaciones'].append((o,aid,a.get('status'),date(d,True),d))
            for s in a.get('suppliers') or []:
                if s.get('id'):
                    rows['proveedores'].append((s['id'],s.get('name')))
                    rows['adjudicaciones_proveedores'].append((o,aid,s['id']))
            for j,i in enumerate(a.get('items') or [],1):
                v=(i.get('unit') or {}).get('value') or {}
                rows['adjudicaciones_items'].append((o,aid,j,*item(i,cat),v.get('amount'),v.get('currency')))
        yield rows

def sql(rows):
    out=[]
    for t in ORDER:
        vals=rows.get(t)
        if vals:out.append('insert into public.'+t+' values '+','.join('('+','.join(map(literal,r))+')' for r in vals)+' on conflict do nothing;')
    return '\n'.join(out)

def main():
    p=argparse.ArgumentParser();p.add_argument('--source',default='2026.jsonl');p.add_argument('--catalog',default='imp_catalogo.tgz');p.add_argument('--out',default='sql_batches');p.add_argument('--batch-size',type=int,default=600000);a=p.parse_args()
    out=Path(a.out);out.mkdir(exist_ok=True);cat=catalog(a.catalog)
    stats=collections.Counter();n=0
    def write(rows):
        nonlocal n
        n+=1;(out/f'{n:04}.sql').write_text(sql(rows),encoding='utf8')
    # Include catalog records before foreign-key dependent purchases.
    batch=collections.defaultdict(list);size=0
    for row in cat.values():
        batch['catalogo_articulos'].append(row);size+=len(str(row));stats['catalogo_articulos']+=1
        if size>=a.batch_size:write(batch);batch=collections.defaultdict(list);size=0
    if batch:write(batch)
    catalog_batches=n
    batch=collections.defaultdict(list);size=0
    with open(a.source,encoding='utf8') as f:
        for rows in generate(f,cat):
            for t,vals in rows.items():
                batch[t].extend(vals);stats[t]+=len(vals);size+=sum(len(str(x)) for x in vals)
            if size>=a.batch_size:write(batch);batch=collections.defaultdict(list);size=0
    if batch:write(batch)
    print(json.dumps({'batches':n,'catalog_batches':catalog_batches,'counts':stats}))
if __name__=='__main__':main()
