defmodule PlausiblePlus.Workers.SlackAlerts do
  @moduledoc "Plausible Plus: hourly Slack alerts (see `PlausiblePlus.Alerts`)."
  use Oban.Worker, queue: :plus_alerts, max_attempts: 1

  @impl Oban.Worker
  def perform(_job) do
    PlausiblePlus.Alerts.run()
    :ok
  end
end
