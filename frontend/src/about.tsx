const repo='https://github.com/abaldosoldini/compradata-uy';
const stages=[
 ['Fuente','ARCE / OCDS','Descargas oficiales compiladas de 2025 y 2026.'],
 ['Procesamiento','Python','Normalización, reconciliación de claves y tratamiento de datos faltantes.'],
 ['Datos e indicadores','PostgreSQL · Supabase','Modelo relacional, consultas SQL y API pública de lectura.'],
 ['Producto web','React · TypeScript · ECharts','Exploración interactiva, períodos comparables y publicación en Cloudflare Pages.']
];
export function About(){return <article className="about">
 <section className="profile-hero" aria-labelledby="profile-name">
  <div className="profile-intro"><p className="eyebrow">Sobre el desarrollador</p><h1 id="profile-name">Alessandro Baldo</h1><p className="profile-title">Automatización, integración de sistemas y análisis de datos</p><p>Estudio la Licenciatura en Estadística en la Udelar y tengo formación en automatización con IA. Desarrollo proyectos que conectan sistemas, transforman datos y hacen más accesible la información.</p><div className="profile-actions"><a className="primary-link" href="https://www.linkedin.com/in/abaldosoldini/">Contactarme por LinkedIn <span aria-hidden="true">↗</span></a><a className="secondary-link" href="https://github.com/abaldosoldini">Ver GitHub <span aria-hidden="true">↗</span></a><a className="phone-link" href="tel:+59898307956">+598 98 307 956</a></div></div>
  <aside className="profile-aside"><span className="eyebrow">Proyecto destacado</span><h2>Compras Públicas UY</h2><p>Observatorio independiente, público y gratuito de las contrataciones estatales de Uruguay.</p><a href="#inicio">Explorar el observatorio →</a><a href={repo}>Ver código y documentación →</a></aside>
 </section>
 <section className="case-section" aria-labelledby="case-heading">
  <div className="case-lead"><div><p className="eyebrow">Caso de estudio</p><h2 id="case-heading">De datos abiertos a una herramienta de consulta</h2></div><p>El desafío: convertir archivos de contratación complejos en información que una empresa, analista o persona curiosa pueda explorar sin conocimientos técnicos ni registro.</p></div>
  <dl className="case-stats"><div><dt>Procedimientos reconciliados</dt><dd>161.054</dd></div><div><dt>Ítems de llamados y adjudicaciones</dt><dd>805.982</dd></div><div><dt>Archivos de origen</dt><dd>2025–2026</dd></div></dl>
  <p className="muted">Cifras de la auditoría de las dos descargas al 20/12/2026. No equivalen al universo nacional ni a conteos anuales.</p>
  <h3>Cómo está construido</h3><ol className="case-pipeline">{stages.map(([name,tech,desc])=><li key={name}><span className="stage-name">{name}</span><strong>{tech}</strong><p>{desc}</p></li>)}</ol>
  <h3>Decisiones que respaldan el resultado</h3><div className="evidence-grid">
   <div><h4>Ingeniería de datos</h4><p>Reconciliación por identificador entre origen y base; conservación de los valores faltantes en lugar de inventar categorías o fechas.</p><a href={repo+'/blob/main/docs/completitud_archivos.md'}>Ver auditoría de completitud →</a></div>
   <div><h4>Estadística aplicada</h4><p>Separación de llamados y adjudicaciones; comparación de períodos equivalentes y exclusión del mes incompleto.</p><a href={repo+'/blob/main/docs/methodology.md'}>Consultar metodología →</a></div>
   <div><h4>Desarrollo e integración</h4><p>Consultas SQL, API de lectura y una interfaz pública sin registro. No depende de IA en producción: los indicadores se calculan de forma determinista.</p><a href={repo+'/tree/main/frontend'}>Ver implementación →</a></div>
  </div>
 </section>
 <section className="case-section"><p className="eyebrow">Otros trabajos</p><h2>Automatización e IA aplicada</h2><div className="other-projects">
 <article><h3>TutorIA</h3><p>Asistente académico que integra un agente de IA con recuperación de contenidos de estudio (RAG), autenticación y selección de materias.</p><p className="project-tech">n8n · Supabase · IA generativa · integración de APIs</p></article>
 <article><h3>Analizador de Reactividad CCD</h3><p>Aplicación de análisis exploratorio de datos de reactividad, con visualización interactiva y exportación a Excel. No es una herramienta de diagnóstico.</p><p className="project-tech">R · Shiny · procesamiento de datos</p></article>
 </div><p className="muted">Proyectos independientes del observatorio. Consultas y demostraciones a través de LinkedIn.</p></section>
 <section className="case-section methodology" id="fuentes"><h2>Cobertura, metodología y fuentes</h2><p>Los datos proceden de ARCE, recopilados en formato OCDS por el <a href="https://data.open-contracting.org/es/publication/43">Registro de Datos de Open Contracting Partnership</a>. Licencia de Datos Abiertos – Uruguay.</p>
 <details open><summary>Qué representan los indicadores</summary><p>Los llamados se cuentan por fecha de inicio (hora de Uruguay) y las adjudicaciones activas por fecha de adjudicación. Son eventos distintos; las adjudicaciones no confirman entrega ni pago. Los rubros pueden superponerse. No se publican montos monetarios ni estimaciones nacionales.</p></details>
 <details><summary>Completitud y valores faltantes</summary><p>Se reconciliaron las claves de las entidades normalizadas de las dos descargas con PostgreSQL; no todos los atributos de OCDS ni todas las compras nacionales. Fechas faltantes o inválidas quedan sin fecha normalizada y fuera de los indicadores anuales. No se imputan modalidades ni códigos de catálogo ausentes. Los artículos se cuentan una vez por adjudicación activa.</p></details>
 <details><summary>Comparación entre años</summary><p>Los años se definen por fecha del evento, no por fecha de actualización del archivo. El comparador utiliza los mismos meses calendario y excluye el mes de la última actualización. Esto no garantiza cobertura equivalente; no se presentan porcentajes de crecimiento. Las fechas de últimos eventos se calculan dentro del período.</p></details>
 <div className="profile-actions"><a className="secondary-link" href={repo}>Repositorio y documentación</a><a className="secondary-link" href={repo+'/blob/main/docs/completitud_archivos.md'}>Auditoría de datos</a></div></section>
 <section className="contact-strip"><div><h2>¿Conversamos?</h2><p>Si te interesa el proyecto o una colaboración en automatización, IA o datos, escribime.</p></div><a className="primary-link" href="https://www.linkedin.com/in/abaldosoldini/">Contactarme por LinkedIn ↗</a></section>
 </article>}
