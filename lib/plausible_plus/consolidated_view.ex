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
  alias Plausible.Stats.QueryBuilder

  @min_sites 2

  @doc "Regular sites of the team the view (or site) belongs to."
  def site_ids(%Site{team_id: team_id}) do
    Repo.all(
      from(s in Site.regular(), where: s.team_id == ^team_id, select: s.id, order_by: s.id)
    )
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
    Repo.exists?(from(s in Site.regular(), where: s.team_id == ^team.id)) and
      not is_nil(get(team))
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

  @doc """
  Numbers for the card on the sites page for the selected range (see
  `PlausiblePlus.SitePeriod`). The longer ranges include imported data.
  """
  # opts: site_ids (only these sites of the team, e.g. a label), now
  def overview(view, period \\ "24h", opts \\ [])

  def overview(%Site{} = view, "24h", opts) do
    {from, now, prev_from} =
      PlausiblePlus.SitePeriod.window("24h", Keyword.get(opts, :now, DateTime.utc_now()))

    ids = Keyword.get(opts, :site_ids)
    sites = team_sites(view, ids)
    current = aggregate(view, from, now, ids)
    previous = aggregate(view, prev_from, from, ids)
    intervals = hourly_24h(sites)

    {:ok,
     %{
       intervals: intervals,
       tick: PlausiblePlus.SitePeriod.tick(intervals),
       unit: :hour,
       timezone: view.timezone,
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

  def overview(%Site{} = view, period, opts) do
    {:ok,
     view
     |> team_sites(Keyword.get(opts, :site_ids))
     |> PlausiblePlus.SitePeriod.combined_overview(period)
     |> Map.put(:timezone, view.timezone)}
  rescue
    error ->
      require Logger
      Logger.error("[Plausible Plus] consolidated overview failed: #{inspect(error)}")
      {:error, :inaccessible}
  end

  defp team_sites(view, nil) do
    Repo.all(from(s in Site.regular(), where: s.team_id == ^view.team_id))
  end

  defp team_sites(view, ids) do
    Repo.all(from(s in Site.regular(), where: s.team_id == ^view.team_id and s.id in ^ids))
  end

  # the per-site 24h charts of Plausible, added up hour by hour
  defp hourly_24h(sites) do
    sites
    |> Plausible.Stats.Clickhouse.last_24h_visitors_hourly_intervals()
    |> Map.values()
    |> Enum.map(& &1.intervals)
    |> Enum.zip_with(fn points ->
      %{interval: hd(points).interval, visitors: points |> Enum.map(& &1.visitors) |> Enum.sum()}
    end)
    |> case do
      [] -> Plausible.Stats.Clickhouse.empty_24h_intervals()
      list -> list
    end
  end

  @metrics [:visitors, :visits, :pageviews, :views_per_visit]

  defp aggregate(view, from, to, ids) do
    query =
      QueryBuilder.build!(view, input_date_range: {:datetime_range, from, to}, metrics: @metrics)

    # a label: count only its sites (the label's ids are always a subset of the team's)
    query =
      if ids, do: struct!(query, consolidated_site_ids: [0 | ids]), else: query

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

  defp change(_current, previous) when is_nil(previous) or previous == 0, do: 0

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
