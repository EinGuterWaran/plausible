defmodule Plausible.Repo.Migrations.PlausiblePlusGithub do
  # Plausible Plus: GitHub repositories per site and their commits ("What you shipped").
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    # one read-only token per team, encrypted
    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.github_connections (
      team_id BIGINT PRIMARY KEY REFERENCES public.teams(id) ON DELETE CASCADE,
      token BYTEA NOT NULL,
      login TEXT,
      updated_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.site_repos (
      id BIGSERIAL PRIMARY KEY,
      site_id BIGINT NOT NULL REFERENCES public.sites(id) ON DELETE CASCADE,
      repo TEXT NOT NULL,
      branch TEXT,
      head_sha TEXT,
      synced_at TIMESTAMP,
      error TEXT,
      inserted_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)

    execute(
      "CREATE UNIQUE INDEX IF NOT EXISTS site_repos_site_repo ON plausible_plus.site_repos (site_id, lower(repo))"
    )

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.commits (
      site_repo_id BIGINT NOT NULL REFERENCES plausible_plus.site_repos(id) ON DELETE CASCADE,
      sha TEXT NOT NULL,
      message TEXT NOT NULL,
      author TEXT,
      bot BOOLEAN NOT NULL DEFAULT false,
      merge BOOLEAN NOT NULL DEFAULT false,
      shipped_at TIMESTAMP NOT NULL,
      files TEXT[],
      PRIMARY KEY (site_repo_id, sha)
    )
    """)

    execute(
      "CREATE INDEX IF NOT EXISTS commits_repo_shipped ON plausible_plus.commits (site_repo_id, shipped_at)"
    )
  end

  def down do
    execute("DROP TABLE IF EXISTS plausible_plus.commits")
    execute("DROP TABLE IF EXISTS plausible_plus.site_repos")
    execute("DROP TABLE IF EXISTS plausible_plus.github_connections")
  end
end
