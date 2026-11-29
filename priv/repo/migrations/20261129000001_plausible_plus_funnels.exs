defmodule Plausible.Repo.Migrations.PlausiblePlusFunnels do
  # Plausible Plus: funnels for the Community Edition.
  # Lives in its own schema "plausible_plus", so it never collides with Plausible's tables.
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.funnels (
      id BIGSERIAL PRIMARY KEY,
      site_id BIGINT NOT NULL REFERENCES public.sites(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      scope TEXT NOT NULL DEFAULT 'session',
      mode TEXT NOT NULL DEFAULT 'sequential',
      steps JSONB NOT NULL,
      inserted_at TIMESTAMP NOT NULL DEFAULT now(),
      updated_at TIMESTAMP NOT NULL DEFAULT now(),
      UNIQUE (site_id, name)
    )
    """)
  end

  def down do
    execute("DROP TABLE IF EXISTS plausible_plus.funnels")
  end
end
