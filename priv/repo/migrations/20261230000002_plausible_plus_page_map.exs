defmodule Plausible.Repo.Migrations.PlausiblePlusPageMap do
  # Plausible Plus: content of a repository's `plausible-pages.json` (file name => pages).
  use Ecto.Migration

  def up,
    do: execute("ALTER TABLE plausible_plus.site_repos ADD COLUMN IF NOT EXISTS page_map JSONB")

  def down, do: execute("ALTER TABLE plausible_plus.site_repos DROP COLUMN IF EXISTS page_map")
end
