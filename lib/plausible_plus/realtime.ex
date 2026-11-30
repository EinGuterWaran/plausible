defmodule PlausiblePlus.Realtime do
  @moduledoc """
  Plausible Plus: minute-level numbers for the sites list.

    * "realtime": current visitors (last 5 minutes, the same rule as
      Plausible's "current visitors"), chart of the last 30 minutes
    * "60m": visitors in the last 60 minutes, compared with the 60 minutes
      before, chart per minute

  All sites are read in a few ClickHouse queries, grouped by site.
  """

  import Ecto.Query
  alias Plausible.ClickhouseRepo

  @doc """
  Current visitors of a team (green dot on the sites page), limited to the
  selected label's sites when there is one.
  """
  def team_current_visitors(nil, _site_ids), do: nil

  def team_current_visitors(team, site_ids) do
    query = from(s in Plausible.Site.regular(), where: s.team_id == ^team.id)
    query = if site_ids, do: where(query, [s], s.id in ^site_ids), else: query
    query |> Plausible.Repo.all() |> current_visitors()
  rescue
    _ -> nil
  end

  @doc "Current visitors over all given sites."
  def current_visitors([]), do: 0

  def current_visitors(sites) do
    sites
    |> totals(minutes_ago(5), now())
    |> Map.values()
    |> Enum.map(& &1.visitors)
    |> Enum.sum()
  rescue
    _ -> 0
  end

  @doc """
  Per-site numbers: `%{site_id => %{intervals, visitors, visits, pageviews,
  prev_visitors, prev_visits, prev_pageviews}}`.
  """
  def per_site([], _period), do: %{}

  def per_site(sites, period) do
    now = now()
    chart_from = minutes_ago(chart_minutes(period), now)
    buckets = buckets(sites, chart_from, now)
    {from, prev_from} = window(period, now)
    current = totals(sites, from, now)
    previous = if prev_from, do: totals(sites, prev_from, from), else: %{}
    minutes = minute_list(chart_from, now)

    Map.new(sites, fn site ->
      by_minute = Map.get(buckets, site.id, %{})
      cur = Map.get(current, site.id, zero())
      prev = Map.get(previous, site.id, zero())

      {site.id,
       %{
         intervals: Enum.map(minutes, &%{interval: &1, visitors: Map.get(by_minute, &1, 0)}),
         visitors: cur.visitors,
         visits: cur.visits,
         pageviews: cur.pageviews,
         prev_visitors: prev.visitors,
         prev_visits: prev.visits,
         prev_pageviews: prev.pageviews
       }}
    end)
  rescue
    error ->
      require Logger
      Logger.error("[Plausible Plus] realtime stats failed: #{inspect(error)}")
      %{}
  end

  defp chart_minutes("realtime"), do: 30
  defp chart_minutes(_), do: 60

  # {start of the counted window, start of the comparison window or nil}
  defp window("realtime", now), do: {minutes_ago(5, now), nil}
  defp window(_, now), do: {minutes_ago(60, now), minutes_ago(120, now)}

  defp now, do: NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
  defp minutes_ago(n, now \\ now()), do: NaiveDateTime.add(now, -n * 60, :second)

  defp zero, do: %{visitors: 0, visits: 0, pageviews: 0}

  defp base(sites, from, to) do
    ids = Enum.map(sites, & &1.id)

    from(e in "events_v2",
      where: e.site_id in ^ids,
      where: e.timestamp >= ^from and e.timestamp <= ^to,
      where: e.name != "engagement"
    )
  end

  defp totals(sites, from, to) do
    sites
    |> base(from, to)
    |> group_by([e], e.site_id)
    |> select([e], %{
      site_id: e.site_id,
      visitors: fragment("uniq(?)", e.user_id),
      visits: fragment("uniq(?)", e.session_id),
      pageviews: fragment("countIf(? = 'pageview')", e.name)
    })
    |> ClickhouseRepo.all()
    |> Map.new(&{&1.site_id, Map.take(&1, [:visitors, :visits, :pageviews])})
  end

  defp buckets(sites, from, to) do
    sites
    |> base(from, to)
    |> group_by([e], [e.site_id, fragment("toStartOfMinute(?)", e.timestamp)])
    |> select([e], %{
      site_id: e.site_id,
      minute: fragment("toStartOfMinute(?)", e.timestamp),
      visitors: fragment("uniq(?)", e.user_id)
    })
    |> ClickhouseRepo.all()
    |> Enum.group_by(& &1.site_id)
    |> Map.new(fn {id, rows} ->
      {id, Map.new(rows, &{NaiveDateTime.truncate(&1.minute, :second), &1.visitors})}
    end)
  end

  defp minute_list(from, to) do
    first = %{from | second: 0} |> NaiveDateTime.add(60, :second)
    last = %{to | second: 0}

    Stream.iterate(first, &NaiveDateTime.add(&1, 60, :second))
    |> Enum.take_while(&(NaiveDateTime.compare(&1, last) != :gt))
  end
end
