defmodule Plausible.Repo.Migrations.PlausiblePlusSiteLabels do
  # Plausible Plus: labels to group sites on the sites page.
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.site_labels (
      id BIGSERIAL PRIMARY KEY,
      team_id BIGINT NOT NULL REFERENCES public.teams(id) ON DELETE CASCADE,
      name TEXT NOT NULL,
      inserted_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)

    execute(
      "CREATE UNIQUE INDEX IF NOT EXISTS site_labels_team_name ON plausible_plus.site_labels (team_id, lower(name))"
    )

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.site_label_sites (
      label_id BIGINT NOT NULL REFERENCES plausible_plus.site_labels(id) ON DELETE CASCADE,
      site_id BIGINT NOT NULL REFERENCES public.sites(id) ON DELETE CASCADE,
      PRIMARY KEY (label_id, site_id)
    )
    """)

    execute(
      "ALTER TABLE plausible_plus.user_settings ADD COLUMN IF NOT EXISTS sites_label BIGINT"
    )
  end

  def down do
    execute("ALTER TABLE plausible_plus.user_settings DROP COLUMN IF EXISTS sites_label")
    execute("DROP TABLE IF EXISTS plausible_plus.site_label_sites")
    execute("DROP TABLE IF EXISTS plausible_plus.site_labels")
  end
end
