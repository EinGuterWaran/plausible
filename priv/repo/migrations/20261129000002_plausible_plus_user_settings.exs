defmodule Plausible.Repo.Migrations.PlausiblePlusUserSettings do
  # Plausible Plus: per-user settings (e.g. how the sites list is sorted).
  # Lives in its own schema "plausible_plus", so it never collides with Plausible's tables.
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.user_settings (
      user_id BIGINT PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
      sites_sort TEXT,
      updated_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)
  end

  def down do
    execute("DROP TABLE IF EXISTS plausible_plus.user_settings")
  end
end
