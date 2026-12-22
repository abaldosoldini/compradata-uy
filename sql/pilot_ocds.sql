-- Ejecutar exclusivamente en el clúster local creado para el piloto.
CREATE SCHEMA IF NOT EXISTS pilot_ocds;
CREATE TABLE IF NOT EXISTS pilot_ocds.execution (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    captured_run text NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    summary jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS pilot_ocds.baseline (
    ocid text PRIMARY KEY,
    source_sha256 text NOT NULL,
    document jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS pilot_ocds.release (
    ocid text NOT NULL,
    release_id text NOT NULL,
    release_at timestamptz NOT NULL,
    payload_sha256 text NOT NULL,
    capture_run text NOT NULL,
    artifact_path text NOT NULL,
    document jsonb NOT NULL,
    PRIMARY KEY (ocid, release_id, release_at, payload_sha256)
);
CREATE TABLE IF NOT EXISTS pilot_ocds.projection (
    ocid text PRIMARY KEY,
    document jsonb NOT NULL,
    normalized jsonb NOT NULL
);
CREATE TABLE IF NOT EXISTS pilot_ocds.difference (
    execution_id bigint NOT NULL REFERENCES pilot_ocds.execution(id),
    ocid text NOT NULL,
    details jsonb NOT NULL
);
REVOKE ALL ON SCHEMA pilot_ocds FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA pilot_ocds FROM PUBLIC;
