-- Run as DBA once after migrations, using psql. The API must never receive this role.
CREATE ROLE ai_buxgalter_backup LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE
    NOINHERIT NOREPLICATION BYPASSRLS;
\password ai_buxgalter_backup
GRANT USAGE ON SCHEMA public TO ai_buxgalter_backup;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO ai_buxgalter_backup;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO ai_buxgalter_backup;
ALTER DEFAULT PRIVILEGES FOR ROLE ai_buxgalter_owner IN SCHEMA public
    GRANT SELECT ON TABLES TO ai_buxgalter_backup;
ALTER DEFAULT PRIVILEGES FOR ROLE ai_buxgalter_owner IN SCHEMA public
    GRANT SELECT ON SEQUENCES TO ai_buxgalter_backup;
DO $$ BEGIN EXECUTE format('GRANT CONNECT ON DATABASE %I TO ai_buxgalter_backup',
    current_database()); END $$;
