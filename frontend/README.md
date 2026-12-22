# Compras Públicas UY - Frontend

Observatorio independiente de las contrataciones públicas de Uruguay.

## Requisitos

- Node.js 22.
- npm.

## Configuración

Copiar .env.example a .env.local.

Configurar la variable:

VITE_API_URL=https://compras-publicas-uy.duckdns.org

La API pública utiliza PostgREST y PostgreSQL alojados en un VPS.
No requiere claves de Supabase.

## Comandos

- npm ci: instalar dependencias.
- npm run dev: iniciar el servidor de desarrollo.
- npm run build: validar TypeScript y compilar.
- npm run preview: previsualizar la compilación.

Para consultar la API desde localhost se requiere un proxy
de desarrollo debido a las restricciones CORS de producción.

## Datos

Los indicadores se elaboran a partir de datos oficiales abiertos.
Su interpretación está sujeta a la cobertura y calidad de las fuentes.
