"""Administrator-only role provisioning. Never run with the API's credentials."""

import os

import psycopg
from psycopg import sql


def main() -> None:
    admin_url = os.environ["ADMIN_DATABASE_URL"].replace(
        "postgresql+psycopg://", "postgresql://", 1
    )
    passwords = {
        "ai_buxgalter_owner": os.environ["DB_OWNER_PASSWORD"],
        "ai_buxgalter_app": os.environ["DB_APP_PASSWORD"],
    }
    if any(len(value) < 16 for value in passwords.values()):
        raise RuntimeError("Database role passwords must have at least 16 characters")
    with psycopg.connect(admin_url, autocommit=True) as conn:
        for role, password in passwords.items():
            exists = conn.execute("SELECT 1 FROM pg_roles WHERE rolname=%s", (role,)).fetchone()
            if not exists:
                conn.execute(sql.SQL("CREATE ROLE {}").format(sql.Identifier(role)))
            conn.execute(
                sql.SQL(
                    "ALTER ROLE {} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE "
                    "NOINHERIT NOREPLICATION NOBYPASSRLS PASSWORD {}"
                ).format(sql.Identifier(role), sql.Literal(password))
            )
        conn.execute("REVOKE ai_buxgalter_owner FROM ai_buxgalter_app")
        conn.execute("ALTER SCHEMA public OWNER TO ai_buxgalter_owner")
        conn.execute("REVOKE ALL ON SCHEMA public FROM PUBLIC")
        conn.execute("GRANT USAGE ON SCHEMA public TO ai_buxgalter_app")
        database = conn.execute("SELECT current_database()").fetchone()[0]
        conn.execute(
            sql.SQL("GRANT CONNECT ON DATABASE {} TO ai_buxgalter_owner, ai_buxgalter_app").format(
                sql.Identifier(database)
            )
        )
        # Only the Phase 1 baseline table needs ownership transfer on an existing database.
        conn.execute("ALTER TABLE IF EXISTS public.alembic_version OWNER TO ai_buxgalter_owner")
    print("Database owner and restricted application role provisioned.")


if __name__ == "__main__":
    main()
