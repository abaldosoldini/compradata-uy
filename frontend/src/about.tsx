const repo='https://github.com/abaldosoldini/compradata-uy';
const stages=[
 ['Fuente','ARCE / OCDS','Descargas oficiales compiladas de 2025 y 2026.'],
 ['Procesamiento','Python','Normalización, reconciliación de claves y tratamiento de datos faltantes.'],
 ['Datos e indicadores','PostgreSQL · Supabase','Modelo relacional, consultas SQL y API pública de lectura.'],
 ['Producto web','React · TypeScript · ECharts','Exploración interactiva, períodos comparables y publicación en Cloudflare Pages.']
];
export function About(){return <article className="about">
 <section className="project-introduction" aria-labelledby="project-title">
  <p className="eyebrow">Acerca del observatorio</p>
  <h1 id="project-title">Compras Públicas UY</h1>
  <p className="profile-title">Información abierta para entender las contrataciones del Estado uruguayo</p>
  <p>Un observatorio independiente, público y gratuito que organiza datos de compras estatales para facilitar su consulta, exploración y análisis. No requiere registro y no representa un sitio oficial del Estado.</p>
  <div className="profile-actions"><a className="primary-link" href="#inicio">Explorar el observatorio →</a><a className="secondary-link" href={repo}>Código y documentación →</a></div>
 </section>
 <section className="case-section" aria-labelledby="case-heading">
  <div className="case-lead"><div><p className="eyebrow">Caso de estudio</p><h2 id="case-heading">De datos abiertos a una herramienta de consulta</h2></div><p>El objetivo es transformar archivos de contratación complejos en información que empresas, analistas y ciudadanía puedan explorar sin conocimientos técnicos ni registro.</p></div>
  <dl className="case-stats"><div><dt>Procedimientos reconciliados</dt><dd>161.054</dd></div><div><dt>Ítems de llamados y adjudicaciones</dt><dd>805.982</dd></div><div><dt>Archivos de origen</dt><dd>2025–2026</dd></div></dl>
  <p className="muted">Cifras correspondientes a los datos procesados de las fuentes oficiales de 2025 y 2026, verificados al 20/12/2026. La cobertura depende de la información publicada en dichas fuentes. Estos totales corresponden a los archivos procesados, no a los indicadores anuales.</p>
  <h3>Cómo está construido</h3><ol className="case-pipeline">{stages.map(([name,tech,desc])=><li key={name}><span className="stage-name">{name}</span><strong>{tech}</strong><p>{desc}</p></li>)}</ol>
  <h3>Decisiones que respaldan el resultado</h3><div className="evidence-grid">
   <div><h4>Ingeniería de datos</h4><p>Reconciliación por identificador entre origen y base; conservación de los valores faltantes en lugar de inventar categorías o fechas.</p><a href={repo+'/blob/main/docs/completitud_archivos.md'}>Ver auditoría de completitud →</a></div>
   <div><h4>Estadística aplicada</h4><p>Separación de llamados y adjudicaciones; comparación de períodos equivalentes y exclusión del mes incompleto.</p><a href={repo+'/blob/main/docs/methodology.md'}>Consultar metodología →</a></div>
   <div><h4>Desarrollo e integración</h4><p>Consultas SQL, API de lectura y una interfaz pública sin registro. No depende de IA en producción: los indicadores se calculan de forma determinista.</p><a href={repo+'/tree/main/frontend'}>Ver implementación →</a></div>
  </div>
 </section>
 <section className="case-section methodology" id="fuentes"><h2>Cobertura, metodología y fuentes</h2><p>Los datos proceden de ARCE, recopilados en formato OCDS por el <a href="https://data.open-contracting.org/es/publication/43">Registro de Datos de Open Contracting Partnership</a>. Licencia de Datos Abiertos – Uruguay.</p>
 <details open><summary>Qué representan los indicadores</summary><p>Los llamados se cuentan por fecha de inicio (hora de Uruguay) y las adjudicaciones activas por fecha de adjudicación. Son eventos distintos; las adjudicaciones no confirman entrega ni pago. Los rubros pueden superponerse. No se publican montos monetarios ni estimaciones nacionales.</p></details>
 <details><summary>Completitud y valores faltantes</summary><p>Se reconciliaron las claves de las entidades normalizadas de las dos descargas con PostgreSQL; no todos los atributos de OCDS ni todas las compras nacionales. Fechas faltantes o inválidas quedan sin fecha normalizada y fuera de los indicadores anuales. No se imputan modalidades ni códigos de catálogo ausentes. Los artículos se cuentan una vez por adjudicación activa.</p></details>
 <details><summary>Comparación entre años</summary><p>Los años se definen por fecha del evento, no por fecha de actualización del archivo. El comparador utiliza los mismos meses calendario y excluye el mes de la última actualización. Esto no garantiza cobertura equivalente; no se presentan porcentajes de crecimiento. Las fechas de últimos eventos se calculan dentro del período.</p></details>
 <div className="profile-actions"><a className="secondary-link" href={repo}>Repositorio y documentación</a><a className="secondary-link" href={repo+'/blob/main/docs/completitud_archivos.md'}>Auditoría de datos</a></div></section>
 <section className="profile-hero" id="contacto" aria-labelledby="profile-name"><div className="profile-intro"><p className="eyebrow">Sobre el desarrollador</p><h2 id="profile-name">Alessandro Baldo</h2><p className="profile-title">Automatización, integración de sistemas y análisis de datos</p><p>Estudiante de Licenciatura en Estadística en la Udelar, con formación en automatización con IA. Desarrollador de Compras Públicas UY.</p><div className="profile-actions"><a className="primary-link" href="https://www.linkedin.com/in/abaldosoldini/">Contactarme por LinkedIn ↗</a><a className="secondary-link" href="https://github.com/abaldosoldini">GitHub ↗</a><a className="phone-link" href="tel:+59898307956">+598 98 307 956</a></div></div><aside className="profile-aside"><h2>Contacto</h2><p>¿Tenés consultas, sugerencias o interés en colaborar con el proyecto? Podés contactarme directamente.</p></aside></section>
 </article>}
