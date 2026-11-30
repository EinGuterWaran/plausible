defmodule Plausible.Repo.Migrations.PlausiblePlusAvatars do
  # Plausible Plus: uploaded profile pictures (instead of Gravatar).
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.avatars (
      user_id BIGINT PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
      content_type TEXT NOT NULL,
      data BYTEA NOT NULL,
      updated_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)
  end

  def down do
    execute("DROP TABLE IF EXISTS plausible_plus.avatars")
  end
end
