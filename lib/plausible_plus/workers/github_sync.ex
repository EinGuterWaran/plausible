defmodule PlausiblePlus.Workers.GithubSync do
  @moduledoc """
  Plausible Plus: reads new commits of the connected GitHub repositories, every 15 minutes
  for all sites and right away for a site that just got a repository.
  """
  use Oban.Worker,
    queue: :plus_github,
    max_attempts: 1,
    unique: [period: 30, states: [:available, :scheduled]]

  @impl Oban.Worker
  def perform(%{args: args}) do
    PlausiblePlus.Github.sync(args["site_id"])
    :ok
  end

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(12)
end
