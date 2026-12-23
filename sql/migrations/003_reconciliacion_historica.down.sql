\set ON_ERROR_STOP on
BEGIN;
SELECT pg_advisory_xact_lock(496843206);

DO $migration$
BEGIN
    IF EXISTS (SELECT FROM etl.historical_sources) OR EXISTS (SELECT FROM etl.historical_decisions) THEN
        RAISE EXCEPTION 'La reversión eliminaría la procedencia de importaciones históricas';
    END IF;
END;
$migration$;

DROP TABLE etl.historical_decisions, etl.historical_sources;
COMMIT;
