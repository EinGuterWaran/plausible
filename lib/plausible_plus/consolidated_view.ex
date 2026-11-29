defmodule PlausiblePlus.ConsolidatedView do
  @moduledoc """
  Plausible Plus: consolidated view ("All sites") for Community Edition.

  Plausible core already knows consolidated views: a site row with
  `consolidated: true` whose stats queries read the events of all regular
  sites of its team. This module provides the pieces that core expects
  from the (non open source) implementation: creating the view, resolving
  the site ids it covers, its stats dates and the 24h overview for the
  card on the sites page. Everything here is written from scratch for CE.
  """

  import Ecto.Query

  alias Plausible.{Repo, Site, Teams}
  alias Plausible.Stats.{Query, QueryBuilder}

  @min_sites 2

  @doc "Regular sites of the team the view (or site) belongs to."
  def site_ids(%Site{team_id: team_id}) do
    Repo.all(from(s in Site.regular(), where: s.team_id == ^team_id, select: s.id, order_by: s.id))
  end

  def get(nil), do: nil

  def get(%Teams.Team{id: team_id}) do
    Repo.one(from(s in Site, where: s.team_id == ^team_id and s.consolidated, limit: 1))
  end

  @doc """
  Returns the team's consolidated view, creating it when the team has at
  least two sites.
  """
  def enable(nil), do: {:error, :no_sites}

  def enable(%Teams.Team{} = team) do
    case get(team) do
      %Site{} = view ->
        {:ok, view}

      nil ->
        sites = Repo.all(from(s in Site.regular(), where: s.team_id == ^team.id))

        if length(sites) < @min_sites do
          {:error, :no_sites}
        else
          create(team, sites)
        end
    end
  end

  defp create(team, sites) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    view = %Site{
      domain: team.identifier,
      timezone: most_common_timezone(sites),
      consolidated: true,
      team_id: team.id,
      native_stats_start_at: earliest(sites, :native_stats_start_at) || now,
      stats_start_date: earliest(sites, :stats_start_date)
    }

    case Repo.insert(view) do
      {:ok, view} -> {:ok, view}
      {:error, _} -> if v = get(team), do: {:ok, v}, else: {:error, :unavailable}
    end
  end

  def ok_to_display?(nil), do: false

  def ok_to_display?(%Teams.Team{} = team) do
    Repo.exists?(from(s in Site.regular(), where: s.team_id == ^team.id)) and not is_nil(get(team))
  end

  def can_manage?(user, team) do
    case Teams.Memberships.team_role(team, user) do
      {:ok, role} when role in [:owner, :admin] -> true
      _ -> false
    end
  end

  @doc """
  Keeps the view's start dates in line with the earliest site of the team,
  so new or removed sites are reflected without extra bookkeeping.
  """
  def change_stats_dates(%Site{} = view) do
    # make sure every site has its start date computed and stored
    from(s in Site.regular(), where: s.team_id == ^view.team_id)
    |> Repo.all()
    |> Enum.each(&Plausible.Sites.stats_start_date/1)

    sites = Repo.all(from(s in Site.regular(), where: s.team_id == ^view.team_id))

    Ecto.Changeset.change(view,
      stats_start_date: earliest(sites, :stats_start_date),
      native_stats_start_at: earliest(sites, :native_stats_start_at) || view.native_stats_start_at
    )
  end

  @doc "Numbers for the card on the sites page: last 24 hours vs the 24 hours before."
  def overview_24h(%Site{} = view, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)
    from = DateTime.add(now, -24, :hour)
    prev_from = DateTime.add(now, -48, :hour)

    current = aggregate(view, from, now)
    previous = aggregate(view, prev_from, from)

    {:ok,
     %{
       intervals: hourly(view, from, now),
       visitors: current.visitors,
       visits: current.visits,
       pageviews: current.pageviews,
       views_per_visit: current.views_per_visit,
       visitors_change: change(current.visitors, previous.visitors),
       visits_change: change(current.visits, previous.visits),
       pageviews_change: change(current.pageviews, previous.pageviews),
       views_per_visit_change: change(current.views_per_visit, previous.views_per_visit)
     }}
  rescue
    error ->
      require Logger
      Logger.error("[Plausible Plus] consolidated overview failed: #{inspect(error)}")
      {:error, :inaccessible}
  end

  @metrics [:visitors, :visits, :pageviews, :views_per_visit]

  defp aggregate(view, from, to) do
    query = QueryBuilder.build!(view, input_date_range: {:datetime_range, from, to}, metrics: @metrics)
    %{results: results} = Plausible.Stats.query(view, query)

    values =
      case results do
        [%{metrics: values} | _] -> values
        _ -> []
      end

    @metrics
    |> Enum.with_index()
    |> Map.new(fn {metric, i} -> {metric, Enum.at(values, i) || 0} end)
  end

  defp hourly(view, from, to) do
    query =
      QueryBuilder.build!(view,
        input_date_range: {:datetime_range, from, to},
        metrics: [:visitors],
        dimensions: ["time:hour"]
      )
      |> Query.set(timezone: "Etc/UTC")

    %{results: results} = Plausible.Stats.query(view, query)

    by_hour =
      Map.new(results, fn %{dimensions: [hour], metrics: [visitors]} ->
        {hour_key(to_string(hour)), visitors || 0}
      end)

    start = %{from | minute: 0, second: 0}

    for offset <- 0..24 do
      hour = DateTime.add(start, offset, :hour)
      key = hour |> DateTime.to_naive() |> NaiveDateTime.to_iso8601() |> hour_key()
      %{interval: DateTime.to_naive(hour), visitors: Map.get(by_hour, key, 0)}
    end
  end

  defp hour_key(value), do: value |> String.replace("T", " ") |> String.slice(0, 13)

  defp change(_current, previous) when previous in [0, nil], do: 0

  defp change(current, previous) do
    round((current - previous) / previous * 100)
  end

  defp earliest(sites, field) do
    sites
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      [%Date{} | _] = dates -> Enum.min(dates, Date)
      values -> Enum.min(values, NaiveDateTime)
    end
  end

  defp most_common_timezone(sites) do
    sites
    |> Enum.frequencies_by(& &1.timezone)
    |> Enum.max_by(fn {_tz, count} -> count end, fn -> {"Etc/UTC", 0} end)
    |> elem(0)
  end
end
