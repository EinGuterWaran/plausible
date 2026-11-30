defmodule Plausible.Repo.Migrations.PlausiblePlusAlerts do
  # Plausible Plus: Slack alerts per team (tracking stopped, traffic drop, traffic spike).
  use Ecto.Migration

  def up do
    execute("CREATE SCHEMA IF NOT EXISTS plausible_plus")

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.team_alerts (
      team_id BIGINT PRIMARY KEY REFERENCES public.teams(id) ON DELETE CASCADE,
      slack_webhook_url TEXT,
      tracking_stopped BOOLEAN NOT NULL DEFAULT true,
      traffic_drop BOOLEAN NOT NULL DEFAULT true,
      traffic_spike BOOLEAN NOT NULL DEFAULT true,
      updated_at TIMESTAMP NOT NULL DEFAULT now()
    )
    """)

    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.alert_state (
      site_id BIGINT NOT NULL REFERENCES public.sites(id) ON DELETE CASCADE,
      kind TEXT NOT NULL,
      active BOOLEAN NOT NULL DEFAULT false,
      sent_at TIMESTAMP,
      PRIMARY KEY (site_id, kind)
    )
    """)
  end

  def down do
    execute("DROP TABLE IF EXISTS plausible_plus.alert_state")
    execute("DROP TABLE IF EXISTS plausible_plus.team_alerts")
  end
end
