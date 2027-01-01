import type {Period} from './periods';
import {REVISADO,projectLimitations,type Evidence} from './limitations';
const repo='https://github.com/abaldosoldini/compradata-uy';
const stages=[
 ['Fuente','ARCE / OCDS','Descargas oficiales compiladas de compras estatales.'],
 ['Procesamiento','Python','Normalización, reconciliación de claves y tratamiento de datos faltantes.'],
 ['Datos e indicadores','PostgreSQL · PostgREST','Modelo relacional, consultas SQL y API pública de lectura.'],
 ['Producto web','React · TypeScript · ECharts','Exploración interactiva por año y filtros globales; publicación en Cloudflare Pages.']
];
const evidence:[Evidence,string][]=[
 ['produccion','Comprobado en los datos publicados'],
 ['archivos','Observado en los archivos de origen'],
 ['pendiente','Pendiente de validar']
];
export function About({periods}:{periods:Period[]|null}){return <article className="about">
 <section className="project-introduction" aria-labelledby="project-title">
  <h1 id="project-title">Compras Públicas UY</h1>
  <p>Observatorio independiente, gratuito y sin registro para explorar las compras estatales de Uruguay. No es un sitio oficial.</p>
  <div className="profile-actions"><a className="primary-link" href="#inicio">Explorar el observatorio →</a><a className="secondary-link" href={repo}>Código y documentación →</a></div>
 </section>
 <section className="case-section" aria-labelledby="case-heading">
  <div className="case-lead"><div><h2 id="case-heading">De datos abiertos a una herramienta de consulta</h2></div><p>Datos oficiales organizados para empresas, analistas y ciudadanía.</p></div>
  {periods&&<p className="muted">{periods.length?'Períodos publicados: '+periods.map(period=>period.anio).join(', ')+'. Publicar un período no acredita que esté completo ni que sea comparable con otros años.':'No hay períodos habilitados.'}</p>}
  <dl className="case-stats" aria-label="Reconciliación de los archivos 2025 y 2026"><div><dt>Procedimientos reconciliados</dt><dd>161.054</dd></div><div><dt>Ítems de llamados y adjudicaciones</dt><dd>805.982</dd></div><div><dt>Archivos de origen</dt><dd>2025–2026</dd></div></dl>
  <p className="muted">Archivos oficiales 2025–2026, verificados al 20/12/2026. Estas cifras y la auditoría publicada corresponden a esos dos archivos, no a todos los períodos publicados. Son totales procesados, no indicadores anuales; la cobertura depende de la fuente.</p>
  <h3>Cómo está construido</h3><ol className="case-pipeline">{stages.map(([name,tech,desc])=><li key={name}><span className="stage-name">{name}</span><strong>{tech}</strong><p>{desc}</p></li>)}</ol>
  <h3>Detrás de los datos</h3><div className="evidence-grid evidence-compact">
   <div>
    <span className="evidence-icon" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"><ellipse cx="12" cy="5" rx="8" ry="3"/><path d="M4 5v7c0 1.7 3.6 3 8 3s8-1.3 8-3V5M4 12v7c0 1.7 3.6 3 8 3s8-1.3 8-3v-7"/></svg></span>
    <span className="evidence-discipline">Ingeniería de datos</span><h4>Trazabilidad de los datos</h4>
    <p>Archivos 2025 y 2026 reconciliados con su origen y valores faltantes preservados.</p>
    <a href={repo+'/blob/main/docs/completitud_archivos.md'}>Ver auditoría <span aria-hidden="true">→</span></a>
   </div>
   <div>
    <span className="evidence-icon" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"><path d="M3 3v18h18M7 17v-5m5 5V7m5 10v-8"/></svg></span>
    <span className="evidence-discipline">Estadística aplicada</span><h4>Indicadores rigurosos</h4>
    <p>Llamados y adjudicaciones diferenciados, con criterios de cálculo transparentes.</p>
    <a href={repo+'/blob/main/docs/methodology.md'}>Ver metodología <span aria-hidden="true">→</span></a>
   </div>
   <div>
    <span className="evidence-icon" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 8h18m-12 3-3 3 3 3m6-6 3 3-3 3"/></svg></span>
    <span className="evidence-discipline">Desarrollo e integración</span><h4>Arquitectura tecnológica</h4>
    <p>PostgreSQL, API de lectura e interfaz web interactiva sin registro.</p>
    <a href={repo+'/tree/main/frontend'}>Ver implementación <span aria-hidden="true">→</span></a>
   </div>
  </div>
 </section>
 <section className="case-section methodology" id="fuentes"><h2>Cobertura, metodología y fuentes</h2><p>Los datos proceden de ARCE, recopilados en formato OCDS por el <a href="https://data.open-contracting.org/es/publication/43">Registro de Datos de Open Contracting Partnership</a>. Licencia de Datos Abiertos – Uruguay.</p>
 <details open id="limitaciones"><summary>Limitaciones conocidas</summary><p>Revisión del {REVISADO.split('-').reverse().join('/')}. Son avisos sobre los datos; no modifican los indicadores.</p>{evidence.map(([kind,title])=><section className="limitation-group" key={kind}><h3>{title}</h3><ul>{projectLimitations(kind).map(text=><li key={text}>{text}</li>)}</ul></section>)}</details>
 <details open><summary>Qué representan los indicadores</summary><p>Los llamados se cuentan por fecha de inicio (hora de Uruguay) y las adjudicaciones por fecha de adjudicación, incluyendo las que tienen estado activo en la fuente. En los archivos analizados, cada adjudicación corresponde a un solo proveedor dentro de una compra, cuando la fuente lo informa. Una compra con tres proveedores puede sumar tres adjudicaciones. Este estado no confirma vigencia contractual, entrega ni pago. Los organismos son distintos con llamados iniciados; los proveedores son distintos con adjudicaciones incluidas. Son unidades de análisis diferentes. Los rubros pueden superponerse. No se publican montos monetarios ni estimaciones nacionales.</p></details>
 <details><summary>Completitud y valores faltantes</summary><p>La auditoría publicada de las claves de las entidades normalizadas corresponde a los archivos 2025 y 2026. No abarca todos los atributos de OCDS ni todas las compras nacionales. Fechas faltantes o inválidas quedan sin fecha normalizada y fuera de los indicadores anuales. No se imputan modalidades ni códigos de catálogo ausentes. Los artículos se cuentan una vez por adjudicación activa.</p></details>
 <details><summary>Períodos de consulta</summary><p>Los años se definen por fecha del evento, no por fecha de actualización del archivo. Las fechas de últimos eventos se calculan dentro del año seleccionado. El aviso de cada período indica si la última actualización informada de la fuente es posterior al cierre de ese año, o si no está informada; ni esa fecha ni las de los últimos eventos garantizan que los datos estén completos.</p></details>
 <div className="profile-actions"><a className="secondary-link" href={repo}>Repositorio y documentación</a><a className="secondary-link" href={repo+'/blob/main/docs/completitud_archivos.md'}>Auditoría de datos</a></div></section>
 <section className="profile-hero" id="contacto" aria-labelledby="profile-name"><div className="profile-intro"><p className="eyebrow">Sobre el desarrollador</p><h2 id="profile-name">Alessandro Baldo</h2><p className="profile-title">Automatización, integración de sistemas y análisis de datos</p><p>Estudiante de Licenciatura en Estadística en la Udelar, con formación en automatización con IA. Desarrollador de Compras Públicas UY.</p><div className="profile-actions"><a className="primary-link" href="https://www.linkedin.com/in/abaldosoldini/">Contactarme por LinkedIn ↗</a><a className="secondary-link" href="https://github.com/abaldosoldini">GitHub ↗</a><a className="phone-link" href="tel:+59898307956">+598 98 307 956</a></div></div><aside className="profile-aside"><h2>Contacto</h2><p>¿Tenés consultas, sugerencias o interés en colaborar con el proyecto? Podés contactarme directamente.</p></aside></section>
 </article>}
