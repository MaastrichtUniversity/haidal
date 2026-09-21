\set ON_ERROR_STOP on
\pset pager off

-- Import the VM2 environment values without putting credentials in the SQL
-- file or psql command-line arguments. Base64 protects values from psql
-- meta-command parsing; it is transport encoding, not encryption.
\set cdm_db_name_b64 `printf '%s' "$CDM_DB_NAME" | base64 | tr -d '\n'`
\set cdm_db_user_b64 `printf '%s' "$CDM_DB_USER" | base64 | tr -d '\n'`
\set cdm_db_password_b64 `printf '%s' "$CDM_DB_PASSWORD" | base64 | tr -d '\n'`
\set webapi_db_name_b64 `printf '%s' "$WEBAPI_DB_NAME" | base64 | tr -d '\n'`

BEGIN;

SELECT count(*) = 1 AS eunomia_source_exists
FROM webapi.source
WHERE source_key = 'EUNOMIA'
\gset

\if :eunomia_source_exists
\else
  \echo 'ERROR: Expected exactly one EUNOMIA WebAPI source.'
  \quit 1
\endif

SELECT count(*) = 1 AS ibd_source_exists
FROM webapi.source
WHERE source_key = 'IBD'
\gset

\if :ibd_source_exists
\else
  \echo 'ERROR: Expected exactly one IBD WebAPI source.'
  \quit 1
\endif

WITH config AS (
  SELECT
    convert_from(
      decode(:'webapi_db_name_b64', 'base64'),
      'UTF8'
    ) AS webapi_db_name,
    convert_from(
      decode(:'cdm_db_user_b64', 'base64'),
      'UTF8'
    ) AS source_username,
    convert_from(
      decode(:'cdm_db_password_b64', 'base64'),
      'UTF8'
    ) AS source_password
)
UPDATE webapi.source
SET
  -- The restored pre-migration schema does not yet have separate
  -- username/password columns, so use PostgreSQL JDBC URL properties.
  source_connection = format(
    'jdbc:postgresql://haidal-cdm:5432/%s?user=%s&password=%s',
    config.webapi_db_name,
    config.source_username,
    config.source_password
  )
FROM config
WHERE source_key = 'EUNOMIA';

WITH config AS (
  SELECT
    convert_from(
      decode(:'cdm_db_name_b64', 'base64'),
      'UTF8'
    ) AS cdm_db_name,
    convert_from(
      decode(:'cdm_db_user_b64', 'base64'),
      'UTF8'
    ) AS source_username,
    convert_from(
      decode(:'cdm_db_password_b64', 'base64'),
      'UTF8'
    ) AS source_password
)
UPDATE webapi.source
SET
  source_connection = format(
    'jdbc:postgresql://haidal-cdm:5432/%s?user=%s&password=%s',
    config.cdm_db_name,
    config.source_username,
    config.source_password
  )
FROM config
WHERE source_key = 'IBD';

WITH config AS (
  SELECT
    convert_from(
      decode(:'cdm_db_name_b64', 'base64'),
      'UTF8'
    ) AS cdm_db_name,
    convert_from(
      decode(:'webapi_db_name_b64', 'base64'),
      'UTF8'
    ) AS webapi_db_name,
    convert_from(
      decode(:'cdm_db_user_b64', 'base64'),
      'UTF8'
    ) AS source_username,
    convert_from(
      decode(:'cdm_db_password_b64', 'base64'),
      'UTF8'
    ) AS source_password
)
SELECT
  EXISTS (
    SELECT 1
    FROM webapi.source, config
    WHERE source_key = 'EUNOMIA'
      AND source_connection = format(
        'jdbc:postgresql://haidal-cdm:5432/%s?user=%s&password=%s',
        config.webapi_db_name,
        config.source_username,
        config.source_password
      )
  )
  AND
  EXISTS (
    SELECT 1
    FROM webapi.source, config
    WHERE source_key = 'IBD'
      AND source_connection = format(
        'jdbc:postgresql://haidal-cdm:5432/%s?user=%s&password=%s',
        config.cdm_db_name,
        config.source_username,
        config.source_password
      )
  ) AS source_configuration_valid
FROM config
\gset

\if :source_configuration_valid
\else
  \echo 'ERROR: WebAPI source verification failed.'
  \quit 1
\endif

COMMIT;
