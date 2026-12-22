CREATE TEMP TABLE rehearsal_matrix (
    anio integer NOT NULL CHECK (anio IN (2025, 2026)),
    fam integer NOT NULL,
    mod text NOT NULL,
    PRIMARY KEY (anio, fam, mod)
) ON COMMIT DROP;
\copy pg_temp.rehearsal_matrix (anio, fam, mod) FROM 'matriz-indicadores.csv' WITH (FORMAT csv, HEADER true, FORCE_NOT_NULL (mod), ENCODING 'UTF8')

DO $matrix$
BEGIN
    IF (SELECT count(*) FROM pg_temp.rehearsal_matrix WHERE anio = 2025) <> 111
       OR (SELECT count(*) FROM pg_temp.rehearsal_matrix WHERE anio = 2026) <> 109 THEN
        RAISE EXCEPTION 'Se requieren las 220 combinaciones históricas (111 y 109 por año)';
    END IF;
END
$matrix$;

CREATE TEMP TABLE rehearsal_responses (
    phase text NOT NULL,
    anio integer NOT NULL,
    fam integer NOT NULL,
    mod text NOT NULL,
    response jsonb NOT NULL CHECK (jsonb_typeof(response) = 'object'),
    PRIMARY KEY (phase, anio, fam, mod)
) ON COMMIT DROP;

-- Estos grants se limitan a las tablas temporales del ensayo.
GRANT SELECT ON pg_temp.rehearsal_matrix TO anon;
GRANT INSERT ON pg_temp.rehearsal_responses TO anon;
SET LOCAL ROLE anon;
SELECT current_user AS rol_rpc_original;
INSERT INTO pg_temp.rehearsal_responses (phase, anio, fam, mod, response)
SELECT 'anterior', anio, fam, mod,
       public.obtener_indicadores_filtrados(anio, nullif(fam, -1), NULL, nullif(mod, ''), 1, 12)
FROM pg_temp.rehearsal_matrix;
RESET ROLE;
