\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
DROP FUNCTION compradata_api.obtener_origen_adjudicaciones(integer,integer,text,text);
NOTIFY pgrst, 'reload schema';
COMMIT;
