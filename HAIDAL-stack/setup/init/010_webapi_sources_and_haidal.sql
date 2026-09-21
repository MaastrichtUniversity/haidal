\set ON_ERROR_STOP on

-- 1) Setup HAIDAL DB schema + defaults
\connect haidal
ALTER ROLE haidal SET search_path = haid, public;

-- 2) Configure WebAPI sources/daimons (in postgres DB)
\connect postgres
TRUNCATE webapi.source_daimon;
TRUNCATE webapi.source;

INSERT INTO webapi.source (
  source_id,
  source_name,
  source_key,
  source_connection,
  source_dialect
)
VALUES (
  1,
  'OHDSI Eunomia Demo Database',
  'EUNOMIA',
  'jdbc:postgresql://broadsea-atlasdb:5432/postgres?user=postgres&password=mypass',
  'postgresql'
);

INSERT INTO webapi.source_daimon
  (source_daimon_id, source_id, daimon_type, table_qualifier, priority)
VALUES
  (1, 1, 0, 'demo_cdm', 0),
  (2, 1, 1, 'demo_cdm', 10),
  (3, 1, 2, 'demo_cdm_results', 0);
