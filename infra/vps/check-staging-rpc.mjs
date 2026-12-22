import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import assert from 'node:assert/strict';

const [mode, fixturesPath, matrixPath, baselinePath, endpoint] = process.argv.slice(2);
assert(['capture', 'verify', 'https'].includes(mode) && fixturesPath && matrixPath && baselinePath,
  'Uso: node check-staging-rpc.mjs capture|verify|https fixtures.json matriz.json baseline.json [puerto u origen]');
const external = mode === 'https';
const port = external ? '33000' : endpoint ?? '33000';
assert(/^\d{1,5}$/.test(port) && Number(port) > 0 && Number(port) <= 65535);
assert.equal(typeof JSON.rawJSON, 'function', 'Se requiere Node.js con JSON.rawJSON');
const host = 'https://compras-publicas-uy.duckdns.org';
const origin = external ? endpoint ?? 'https://compras-publicas-uy.pages.dev' : undefined;
if (origin) assert(origin === new URL(origin).origin && origin.startsWith('https://'));
const api = external ? host + '/rest/v1' : 'http://127.0.0.1:' + port;
const fixtures = JSON.parse(await readFile(fixturesPath, 'utf8'));
const { ocid, organismo, proveedor, textoOrganismo, textoProveedor } = fixtures;
for (const value of [ocid, organismo, proveedor, textoOrganismo, textoProveedor]) {
  assert(typeof value === 'string' && value.trim().length >= 2, 'Fixture faltante');
}
const matrix = JSON.parse(await readFile(matrixPath, 'utf8'));
assert(Array.isArray(matrix) && matrix.length === 220, 'Se requiere la matriz histórica de 220 objetos');
assert(matrix.every(args => args && !Array.isArray(args) && typeof args === 'object'
  && [2025, 2026].includes(args.p_anio)));
assert.equal(new Set(matrix.map(args => JSON.stringify(sorted(args)))).size, 220, 'Matriz con duplicados');

const blocks = ['summary', 'monthly', 'categories', 'modalities', 'buyers', 'suppliers', 'categoryModalities'];
const empty = '__compradata_staging_sin_coincidencias__';
const year = { p_anio: 2025 };
const absentYear = { p_anio: 1900 };
const list = x => Array.isArray(x) && x.length > 0;
const emptyList = x => Array.isArray(x) && x.length === 0;
const positive = (x, key) => number(x?.[key]) > 0;
const zero = (x, key) => x?.[key] !== undefined && number(x[key]) === 0;

function number(value) {
  return value && typeof value === 'object' && Object.hasOwn(value, 'rawJSON') ? Number(value.rawJSON) : NaN;
}

function sorted(value) {
  if (Array.isArray(value)) return value.map(sorted);
  if (value && typeof value === 'object' && !Object.hasOwn(value, 'rawJSON')) {
    return Object.fromEntries(Object.keys(value).sort().map(key => [key, sorted(value[key])]));
  }
  return value;
}

function hash(value) {
  return createHash('sha256').update(JSON.stringify(sorted(value)), 'utf8').digest('hex');
}

async function request(path, args, headers = {}) {
  const options = { signal: AbortSignal.timeout(60000), redirect: 'error', headers };
  if (args !== undefined) {
    options.method = 'POST';
    options.body = JSON.stringify(args);
    options.headers = { 'Content-Type': 'application/json', ...headers };
  }
  const response = await fetch(api + path, options);
  const body = await response.text();
  const data = JSON.parse(body, (_key, value, context) =>
    typeof value === 'number' ? JSON.rawJSON(context.source) : value);
  return { status: response.status, data, headers: response.headers };
}

async function rpc(name, args) {
  const { status, data, headers } = await request('/rpc/' + name, args,
    external ? { Origin: origin, apikey: 'prueba-compatible' } : {});
  assert.equal(status, 200, name + ' ' + JSON.stringify(args) + ' ' + JSON.stringify(data));
  if (external) assert.equal(headers.get('access-control-allow-origin'), origin, name);
  return data;
}

const cases = [
  ['buscar_llamados_explorador', { ...year, p_limite: 2 }, list],
  ['buscar_llamados_explorador', { ...year, p_texto: empty }, emptyList],
  ['buscar_organismos_filtrados', { ...year, p_texto: textoOrganismo }, list],
  ['buscar_organismos_filtrados', { ...year, p_texto: empty }, emptyList],
  ['buscar_proveedores_filtrados', { ...year, p_texto: textoProveedor }, list],
  ['buscar_proveedores_filtrados', { ...year, p_texto: empty }, emptyList],
  ['obtener_articulos_adjudicados', { ...year, p_limite: 2 }, x => list(x?.articulos)],
  ['obtener_articulos_adjudicados', { ...year, p_texto: empty }, x => emptyList(x?.articulos)],
  ['obtener_articulos_filtrados', { ...year, p_limite: 2 }, x => list(x?.articulos)],
  ['obtener_articulos_filtrados', { ...year, p_organismo: organismo, p_limite: 2 }, x => list(x?.articulos)],
  ['obtener_articulos_filtrados', { ...year, p_organismo: empty }, x => emptyList(x?.articulos)],
  ['obtener_detalle_llamado', { ...year, p_ocid: ocid }, x => x?.ocid === ocid && list(x.items) && list(x.proveedores)],
  ['obtener_detalle_llamado', { ...year, p_ocid: empty }, x => x === null],
  ['obtener_evolucion_mensual', year, x => list(x) && x.some(row => positive(row, 'llamados'))],
  ['obtener_evolucion_mensual', absentYear, x => x.length === 12 && x.every(row => zero(row, 'llamados') && zero(row, 'adjudicaciones'))],
  ['obtener_indicadores_filtrados', year, x => positive(x?.summary, 'llamados')],
  ['obtener_indicadores_filtrados', { ...year, p_mes_desde: 1, p_mes_hasta: 3, p_organismo: empty },
    x => zero(x?.summary, 'llamados') && zero(x?.summary, 'adjudicaciones') && emptyList(x?.buyers)],
  ['obtener_modalidades', year, list],
  ['obtener_modalidades', absentYear, emptyList],
  ['obtener_modalidades_por_rubro', year, list],
  ['obtener_modalidades_por_rubro', absentYear, emptyList],
  ['obtener_opciones_globales', {}, x => list(x?.organismos) && list(x?.categorias) && list(x?.modalidades)],
  ['obtener_perfil_organismo', { ...year, p_perfil: organismo }, x => positive(x, 'adjudicaciones')],
  ['obtener_perfil_organismo', { ...year, p_perfil: empty }, x => zero(x, 'llamados') && zero(x, 'adjudicaciones')],
  ['obtener_perfil_proveedor', { ...year, p_proveedor: proveedor }, x => positive(x, 'adjudicaciones')],
  ['obtener_perfil_proveedor', { ...year, p_proveedor: empty }, x => zero(x, 'adjudicaciones')],
  ['obtener_ranking_organismos', year, list],
  ['obtener_ranking_organismos', absentYear, emptyList],
  ['obtener_ranking_proveedores', year, list],
  ['obtener_ranking_proveedores', absentYear, emptyList],
  ['obtener_resumen', year, x => positive(x, 'llamados')],
  ['obtener_resumen', absentYear, x => x === null],
];

if (external) {
  const options = corsOrigin => ({
    method: 'OPTIONS',
    headers: {
      Origin: corsOrigin,
      'Access-Control-Request-Method': 'POST',
      'Access-Control-Request-Headers': 'apikey,content-type',
    },
  });
  async function probe(url, init, status) {
    const response = await fetch(url, { ...init, redirect: 'manual', signal: AbortSignal.timeout(45000) });
    await response.body?.cancel();
    assert.equal(response.status, status, url);
    return response.headers;
  }
  const redirect = await probe(host.replace('https:', 'http:') + '/rest/v1/rpc/obtener_resumen', {}, 308);
  assert.equal(redirect.get('location'), api + '/rpc/obtener_resumen');
  for (const name of new Set(cases.map(([name]) => name))) {
    const headers = await probe(api + '/rpc/' + name, options(origin), 204);
    assert.equal(headers.get('access-control-allow-origin'), origin, name);
    const tokens = key => (headers.get(key) ?? '').toLowerCase().split(',').map(value => value.trim());
    assert(tokens('access-control-allow-methods').includes('post'), name);
    for (const header of ['apikey', 'content-type']) assert(tokens('access-control-allow-headers').includes(header), name);
  }
  const foreign = await probe(api + '/rpc/obtener_resumen', options('https://example.invalid'), 204);
  assert.equal(foreign.get('access-control-allow-origin'), null);
  const post = { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' };
  for (const path of [
    '/rest/v1/rpc/buscar_contrataciones', '/rest/v1/rpc/obtener_categorias',
    '/rest/v1/rpc/obtener_comparacion_periodo', '/rest/v1/rpc/obtener_filtros',
    '/rest/v1/rpc/fechas_periodo', '/rest/v1/rpc/no_existe',
    '/rest/v1/llamados', '/rest/v1/cache_resumen_anual', '/rpc/obtener_resumen', '/',
  ]) {
    await probe(host + path, post, 404);
    await probe(host + path, options(origin), 404);
  }
  for (const method of ['GET', 'PUT', 'PATCH', 'DELETE', 'HEAD']) {
    await probe(api + '/rpc/obtener_resumen', { method }, 404);
  }
  await probe(api + '/rpc/obtener_resumen', { ...post, body: JSON.stringify({ padding: 'x'.repeat(17000) }) }, 413);
}

const result = { matrix: hash(matrix), fixtures: hash(fixtures), cases: {}, blocks: {} };
for (const [name, args, validate] of cases) {
  const data = await rpc(name, args);
  assert(validate(data), name + ' no satisface el contrato para ' + JSON.stringify(args));
  result.cases[name + ' ' + JSON.stringify(sorted(args))] = hash(data);
}
const hashes = Object.fromEntries(blocks.map(key => [key, []]));
for (const args of matrix) {
  const data = await rpc('obtener_indicadores_filtrados', args);
  for (const key of blocks) {
    assert(Object.hasOwn(data, key), 'Bloque faltante: ' + key);
    hashes[key].push(hash(data[key]));
  }
}
for (const key of blocks) result.blocks[key] = hash(hashes[key]);

if (mode === 'capture') {
  await writeFile(baselinePath, JSON.stringify(result, null, 2) + '\n', { flag: 'wx', mode: 0o600 });
} else {
  const baseline = JSON.parse(await readFile(baselinePath, 'utf8'));
  assert.deepEqual(result, baseline, 'Diferencias contra la línea base de staging');
  async function denied(path, args, headers, status, code) {
    const response = await request(path, args, headers);
    assert.equal(response.status, status, path + ' ' + JSON.stringify(response.data));
    assert.equal(response.data.code, code, path);
  }
  const excluded = {
    buscar_contrataciones: year,
    obtener_categorias: year,
    obtener_comparacion_periodo: {},
    obtener_filtros: year,
    no_existe: {},
  };
  for (const [name, args] of Object.entries(excluded)) {
    if (external) continue; // El proxy devuelve 404 antes de PostgREST.
    await denied('/rpc/' + name, args, {}, 404, 'PGRST202');
  }
  const tables = {
    adjudicaciones: 'ocid', adjudicaciones_proveedores: 'proveedor_id', catalogo_articulos: 'codigo',
    llamados: 'titulo', llamados_items: 'descripcion', organismos: 'nombre',
    procedimientos: 'organismo_id', proveedores: 'nombre', adjudicaciones_items: 'ocid',
  };
  for (const [table, column] of Object.entries(tables)) {
    if (external) continue;
    await denied('/' + table + '?select=' + column + '&limit=1', undefined, {}, 404, 'PGRST205');
  }
  if (!external) {
    await denied('/cache_resumen_anual?limit=1', undefined, {}, 404, 'PGRST205');
    await denied('/rpc/fechas_periodo', { p_inicio: '2025-01-01', p_fin: '2025-02-01' }, {}, 404, 'PGRST202');
  }
  for (const schema of ['public', 'indicadores']) {
    await denied('/rpc/obtener_resumen', year, { 'Content-Profile': schema }, 406, 'PGRST106');
    if (!external) await denied('/llamados?select=titulo&limit=1', undefined, { 'Accept-Profile': schema }, 406, 'PGRST106');
  }
}
console.table(result.blocks);
