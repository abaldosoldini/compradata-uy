\set ON_ERROR_STOP on
\set apply false
\set rehearse_matrix true
SELECT current_database() = 'compradata' AND current_user = 'compradata_bootstrap'
       AND (SELECT system_identifier::text FROM pg_control_system()) = :'staging_id'
       AS staging_verified
\gset
\if :staging_verified
\else
  DO $$ BEGIN RAISE EXCEPTION 'Destino del ensayo no confirmado como staging'; END $$;
\endif
\ir audit-reader.sql
\ir harden-staging.sql
\if :references_match
\else
  DO $$ BEGIN
    RAISE EXCEPTION 'El ensayo se revirtió. Uno o más MD5 históricos quedaron sin verificar';
  END $$;
\endif
