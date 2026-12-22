CREATE SCHEMA IF NOT EXISTS etl;
CREATE TABLE IF NOT EXISTS etl.etl_runs (
    sha256 text PRIMARY KEY CHECK (sha256 ~ '^[a-f0-9]{64}$'),
    snapshot_year integer NOT NULL,
    source_file text NOT NULL,
    plan_sha256 text NOT NULL,
    result jsonb NOT NULL,
    finished_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE IF NOT EXISTS etl.etl_changes (
    file_sha256 text NOT NULL REFERENCES etl.etl_runs(sha256),
    ocid text NOT NULL,
    classification text NOT NULL,
    reason text,
    before_sha256 text,
    after_sha256 text,
    PRIMARY KEY (file_sha256, ocid)
);
REVOKE ALL ON SCHEMA etl FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA etl FROM PUBLIC;
