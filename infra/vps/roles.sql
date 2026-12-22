-- Run once as the bootstrap administrator in the empty staging database.
-- Set login passwords interactively with psql's \password before enabling LOGIN.
BEGIN;
CREATE ROLE anon NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE ROLE authenticated NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE ROLE compradata_authenticator NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE ROLE compradata_import NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
GRANT anon TO compradata_authenticator;
REVOKE CONNECT, TEMPORARY ON DATABASE compradata FROM PUBLIC;
GRANT CONNECT ON DATABASE compradata TO compradata_authenticator, compradata_import;
GRANT TEMPORARY ON DATABASE compradata TO compradata_import;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
COMMIT;
