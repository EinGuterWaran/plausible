defmodule Plausible.Repo.Migrations.PlausiblePlusSitesPeriod do
  # Plausible Plus: remembered time range of the sites list.
  use Ecto.Migration

  def up do
    execute("ALTER TABLE plausible_plus.user_settings ADD COLUMN IF NOT EXISTS sites_period TEXT")
  end

  def down do
    execute("ALTER TABLE plausible_plus.user_settings DROP COLUMN IF EXISTS sites_period")
  end
end
