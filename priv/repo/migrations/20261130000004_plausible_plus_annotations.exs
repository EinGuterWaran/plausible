defmodule Plausible.Repo.Migrations.PlausiblePlusAnnotations do
  # Plausible Plus: notes on a date in the dashboard graph (launches, campaigns, outages).
  # Own schema, so it never collides with Plausible's own annotations when a CE release ships them.
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.annotations (
      id BIGSERIAL PRIMARY KEY,
      site_id BIGINT NOT NULL REFERENCES public.sites(id) ON DELETE CASCADE,
      date DATE NOT NULL,
      text TEXT NOT NULL,
      user_id BIGINT REFERENCES public.users(id) ON DELETE SET NULL,
      inserted_at TIMESTAMP NOT NULL DEFAULT now(),
      updated_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)

    execute(
      "CREATE INDEX IF NOT EXISTS annotations_site_date ON plausible_plus.annotations (site_id, date)"
    )
  end

  def down do
    execute("DROP TABLE IF EXISTS plausible_plus.annotations")
  end
end
