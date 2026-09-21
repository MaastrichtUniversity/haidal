-- Create HAIDAL role/user (safe to run only on fresh init)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'haidal') THEN
    CREATE ROLE haidal LOGIN PASSWORD 'mypass';
  END IF;
END$$;

-- Create HAIDAL database
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = 'haidal') THEN
    CREATE DATABASE haidal OWNER haidal;
  END IF;
END$$;

-- -- Optional: create a default schema inside HAIDAL database and set privileges
-- \connect haidal

-- CREATE SCHEMA IF NOT EXISTS haidal AUTHORIZATION haidal;

-- -- Optional: make haidal the default schema for that user
-- ALTER ROLE haidal SET search_path = haidal, public;

-- -- Optional: allow haidal to create objects in public too (if you want)
-- GRANT CREATE ON SCHEMA public TO haidal;
