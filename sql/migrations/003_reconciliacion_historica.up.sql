\set ON_ERROR_STOP on
BEGIN;
SELECT pg_advisory_xact_lock(496843206);

CREATE TABLE etl.historical_sources (
    file_sha256 text NOT NULL REFERENCES etl.etl_runs(sha256),
    ocid text NOT NULL,
    source jsonb NOT NULL,
    PRIMARY KEY (file_sha256, ocid)
);

CREATE TABLE etl.historical_decisions (
    file_sha256 text NOT NULL REFERENCES etl.etl_runs(sha256),
    entity text NOT NULL,
    entity_key jsonb NOT NULL,
    decision text NOT NULL,
    conflicts jsonb NOT NULL,
    before_sha text,
    incoming_sha text,
    after_sha text
);
CREATE INDEX ON etl.historical_decisions (file_sha256, entity);

REVOKE ALL ON etl.historical_sources, etl.historical_decisions FROM PUBLIC, anon, authenticated;
COMMIT;
