defmodule Plausible.Repo.Migrations.PlausiblePlusBotFilterDefaultOn do
  # Plausible Plus: bots are hidden unless a site says otherwise. A row is now the choice for a
  # site (on or off) and no row means the default.
  use Ecto.Migration

  def up do
    execute("""
    ALTER TABLE plausible_plus.bot_filter
    ADD COLUMN IF NOT EXISTS enabled BOOLEAN NOT NULL DEFAULT true
    """)
  end

  def down do
    execute("DELETE FROM plausible_plus.bot_filter WHERE NOT enabled")
    execute("ALTER TABLE plausible_plus.bot_filter DROP COLUMN IF EXISTS enabled")
  end
end
