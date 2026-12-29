defmodule Plausible.Repo.Migrations.PlausiblePlusBotFilter do
  # Plausible Plus: sites that hide obvious bots from their stats.
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.bot_filter (
      site_id BIGINT PRIMARY KEY REFERENCES public.sites(id) ON DELETE CASCADE,
      enabled_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)
  end

  def down, do: execute("DROP TABLE IF EXISTS plausible_plus.bot_filter")
end
