defmodule PlausiblePlus.SitePeriod do
  @moduledoc """
  Plausible Plus: time range for the sites list (cards, "All sites" card and
  sorting by visitors). Plausible only shows the last 24 hours there; this
  adds 7 days, 30 days, 12 months and all time. The choice is remembered per
  user in `plausible_plus.user_settings`.

  "24h" uses Plausible's own 24h numbers (a rolling window). The longer
  ranges are calendar days in each site's timezone up to today and go
  through Plausible's stats engine with imported data included, so they
  match the site dashboards. They are compared with the range of the same
  length right before; "all time" has no comparison.
  """

  alias Plausible.Repo

  @options [
    {"realtime", "Realtime", "now"},
    {"60m", "Last 60 minutes", "last 60 min"},
    {"24h", "Last 24 hours", "last 24h"},
    {"7d", "Last 7 days", "last 7 days"},
    {"30d", "Last 30 days", "last 30 days"},
    {"12mo", "Last 12 months", "last 12 months"},
    {"all", "All time", "total"}
  ]
  @default "24h"
  # charts keep the same width as Plausible's 24h chart (24 steps of 20)
  @chart_width 480
  @cache_ttl_ms 60_000

  def options, do: Enum.map(@options, fn {key, label, _} -> {key, label} end)
  def default, do: @default
  def valid?(period), do: Enum.any?(@options, fn {key, _, _} -> key == period end)

  def label(period),
    do: Enum.find_value(@options, "Last 24 hours", fn {k, l, _} -> if k == period, do: l end)

  def short_label(period),
    do: Enum.find_value(@options, "last 24h", fn {k, _, s} -> if k == period, do: s end)

  # ---------- remembered choice ----------

  def get(%{id: user_id}) do
    case Repo.query("SELECT sites_period FROM plausible_plus.user_settings WHERE user_id = $1", [
           user_id
         ]) do
      {:ok, %{rows: [[period]]}} when is_binary(period) ->
        if valid?(period), do: period, else: @default

      _ ->
        @default
    end
  rescue
    _ -> @default
  end

  def get(_), do: @default

  def put(%{id: user_id}, period) do
    if valid?(period) do
      Repo.query(
        """
        INSERT INTO plausible_plus.user_settings (user_id, sites_period, updated_at)
        VALUES ($1, $2, now())
        ON CONFLICT (user_id) DO UPDATE SET sites_period = EXCLUDED.sites_period, updated_at = now()
        """,
        [user_id, period]
      )
    end

    :ok
  rescue
    _ -> :ok
  end

  # ---------- cards ----------

  @doc """
  Per-site numbers for the cards, same shape as
  `Plausible.Stats.Clickhouse.last_24h_visitors_hourly_intervals/1`:
  `%{domain => %{intervals: [...], visitors: n, change: pct}}`, plus
  `:period_label` and `:tick` for the card. `change` is nil for all time.
  """
  def site_stats([], _period), do: %{}

  def site_stats(sites, "24h") do
    timezones = Map.new(sites, &{&1.domain, &1.timezone})

    sites
    |> Plausible.Stats.Clickhouse.last_24h_visitors_hourly_intervals()
    |> Map.new(fn {domain, stats} ->
      extra = decoration("24h", stats) |> Map.put(:timezone, timezones[domain])
      {domain, Map.merge(stats, extra)}
    end)
  end

  def site_stats(sites, period) when period in ["realtime", "60m"] do
    stats = PlausiblePlus.Realtime.per_site(sites, period)

    Map.new(sites, fn site ->
      st = Map.get(stats, site.id, empty())

      card = %{
        intervals: st.intervals,
        visitors: st.visitors,
        change:
          if(period == "realtime", do: nil, else: card_change(st.visitors, st.prev_visitors))
      }

      extra = period |> decoration(card) |> Map.put(:timezone, site.timezone)
      {site.domain, Map.merge(card, extra)}
    end)
  end

  def site_stats(sites, period) do
    stats = per_site(sites, period)

    Map.new(sites, fn site ->
      st = Map.fetch!(stats, site.id)

      card = %{
        intervals: st.intervals,
        visitors: st.visitors,
        change: if(period == "all", do: nil, else: card_change(st.visitors, st.prev_visitors))
      }

      {site.domain, Map.merge(card, decoration(period, card))}
    end)
  end

  @doc "Visitors per site for the selected range (used for sorting)."
  def visitors([], _period), do: %{}

  def visitors(sites, "24h") do
    sites
    |> Plausible.Stats.Clickhouse.last_24h_visitors_hourly_intervals()
    |> Map.new(fn {domain, %{visitors: v}} -> {domain, v || 0} end)
  end

  def visitors(sites, period) when period in ["realtime", "60m"] do
    stats = PlausiblePlus.Realtime.per_site(sites, period)
    Map.new(sites, fn site -> {site.domain, get_in(stats, [site.id, :visitors]) || 0} end)
  end

  def visitors(sites, period) do
    stats = per_site(sites, period)
    Map.new(sites, fn site -> {site.domain, stats[site.id].visitors} end)
  end

  @doc """
  The "All sites" card for the longer ranges: the sum of all sites, each
  with its imported data. Plausible counts visitors per site, so the sum
  equals the combined unique visitors.
  """
  def combined_overview(sites, period) do
    stats =
      if period in ["realtime", "60m"],
        do: sites |> PlausiblePlus.Realtime.per_site(period) |> Map.values(),
        else: sites |> per_site(period) |> Map.values()

    sum = fn key -> stats |> Enum.map(&Map.get(&1, key, 0)) |> Enum.sum() end

    current = %{visitors: sum.(:visitors), visits: sum.(:visits), pageviews: sum.(:pageviews)}

    previous = %{
      visitors: sum.(:prev_visitors),
      visits: sum.(:prev_visits),
      pageviews: sum.(:prev_pageviews)
    }

    intervals = combine_intervals(stats)
    change = fn c, p -> if period in ["all", "realtime"], do: nil, else: pct(c, p) end

    %{
      intervals: intervals,
      tick: tick(intervals),
      unit: unit(period),
      visitors: current.visitors,
      visits: current.visits,
      pageviews: current.pageviews,
      views_per_visit: views_per_visit(current),
      visitors_change: change.(current.visitors, previous.visitors),
      visits_change: change.(current.visits, previous.visits),
      pageviews_change: change.(current.pageviews, previous.pageviews),
      views_per_visit_change: change.(views_per_visit(current), views_per_visit(previous))
    }
  end

  @doc "Rolling window ending now (used for the 24h numbers)."
  def window(period, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    seconds =
      case period do
        "7d" -> 7 * 86_400
        "30d" -> 30 * 86_400
        "12mo" -> 365 * 86_400
        _ -> 86_400
      end

    from = DateTime.add(now, -seconds, :second)
    {from, now, DateTime.add(from, -seconds, :second)}
  end

  def tick(intervals) do
    case length(intervals) do
      n when n > 1 -> max(div(@chart_width, n - 1), 1)
      _ -> 20
    end
  end

  defp decoration(period, stats) do
    %{period_label: short_label(period), tick: tick(stats.intervals), unit: unit(period)}
  end

  def unit(period) when period in ["realtime", "60m"], do: :minute
  def unit("24h"), do: :hour
  def unit(period) when period in ["12mo", "all"], do: :month
  def unit(_), do: :day

  # ---------- obvious bots ----------

  @doc """
  How many visitors of the selected range look like obvious bots, per site:
  `%{site_id => %{visitors: n, bots: n}}`. The live ranges are not judged.
  """
  def bots(_sites, period) when period in ["realtime", "60m"], do: %{}

  def bots(sites, period) do
    sites
    |> Task.async_stream(&{&1.id, site_bots(&1, period)},
      max_concurrency: 4,
      timeout: 30_000,
      on_timeout: :kill_task
    )
    |> Enum.flat_map(fn
      {:ok, pair} -> [pair]
      _ -> []
    end)
    |> Map.new()
  end

  defp site_bots(site, period) do
    range =
      if period == "24h" do
        {from, to, _} = window("24h")
        {:datetime_range, from, to}
      else
        {from, to, _} = date_range(site, period)
        {:date_range, from, to}
      end

    site
    |> Plausible.Stats.QueryBuilder.build!(input_date_range: range, metrics: [:visitors])
    |> PlausiblePlus.Bots.count()
  end

  @doc "Forget the numbers of this process, e.g. after bots were hidden or shown."
  def clear_cache, do: Process.delete(:plus_site_period_cache)

  # ---------- per-site numbers through Plausible's stats engine ----------

  # Computed once per minute per LiveView process, because the cards, the
  # "All sites" card and sorting all need them in the same render.
  defp per_site(sites, period) do
    today = Date.utc_today()
    cache = Process.get(:plus_site_period_cache, %{})
    now_ms = System.monotonic_time(:millisecond)

    {cached, missing} =
      Enum.reduce(sites, {%{}, []}, fn site, {hit, miss} ->
        case Map.get(cache, {site.id, period, today}) do
          {at, value} when now_ms - at < @cache_ttl_ms -> {Map.put(hit, site.id, value), miss}
          _ -> {hit, [site | miss]}
        end
      end)

    fresh =
      missing
      |> Task.async_stream(&{&1.id, site_numbers(&1, period)},
        max_concurrency: 6,
        timeout: 30_000,
        on_timeout: :kill_task
      )
      |> Enum.flat_map(fn
        {:ok, pair} -> [pair]
        _ -> []
      end)
      |> Map.new()

    new_cache =
      Enum.reduce(fresh, cache, fn {id, value}, acc ->
        Map.put(acc, {id, period, today}, {now_ms, value})
      end)

    Process.put(:plus_site_period_cache, new_cache)

    Map.new(sites, fn site ->
      {site.id, Map.get(cached, site.id) || Map.get(fresh, site.id) || empty()}
    end)
  end

  defp empty do
    %{
      intervals: [%{interval: 0, visitors: 0}, %{interval: 1, visitors: 0}],
      visitors: 0,
      visits: 0,
      pageviews: 0,
      prev_visitors: 0,
      prev_visits: 0,
      prev_pageviews: 0
    }
  end

  defp site_numbers(site, period) do
    {from, to, prev} = date_range(site, period)
    current = aggregate(site, from, to)

    previous =
      case prev do
        {prev_from, prev_to} -> aggregate(site, prev_from, prev_to)
        nil -> %{visitors: 0, visits: 0, pageviews: 0}
      end

    unit = if period in ["12mo", "all"], do: :month, else: :day

    %{
      intervals: timeseries(site, from, to, unit),
      visitors: current.visitors,
      visits: current.visits,
      pageviews: current.pageviews,
      prev_visitors: previous.visitors,
      prev_visits: previous.visits,
      prev_pageviews: previous.pageviews
    }
  rescue
    error ->
      require Logger
      Logger.error("[Plausible Plus] site stats for #{site.domain} failed: #{inspect(error)}")
      empty()
  end

  defp date_range(site, period) do
    today = today(site)

    case period do
      "7d" ->
        {Date.add(today, -6), today, {Date.add(today, -13), Date.add(today, -7)}}

      "30d" ->
        {Date.add(today, -29), today, {Date.add(today, -59), Date.add(today, -30)}}

      "12mo" ->
        first = today |> Date.beginning_of_month() |> Date.shift(month: -11)
        {first, today, {Date.shift(first, month: -12), Date.add(first, -1)}}

      "all" ->
        start = Plausible.Sites.stats_start_date(site) || today
        {Enum.min([start, today], Date), today, nil}
    end
  end

  defp today(site) do
    case DateTime.now(site.timezone || "Etc/UTC") do
      {:ok, now} -> DateTime.to_date(now)
      _ -> Date.utc_today()
    end
  end

  defp build(site, from, to, opts) do
    Plausible.Stats.QueryBuilder.build!(
      site,
      [input_date_range: {:date_range, from, to}, include: [imports: true]] ++ opts
    )
  end

  defp aggregate(site, from, to) do
    query = build(site, from, to, metrics: [:visitors, :visits, :pageviews])

    case Plausible.Stats.query(site, query).results do
      [%{metrics: [v, vi, pv]} | _] -> %{visitors: v || 0, visits: vi || 0, pageviews: pv || 0}
      _ -> %{visitors: 0, visits: 0, pageviews: 0}
    end
  end

  defp timeseries(site, from, to, unit) do
    dimension = if unit == :month, do: "time:month", else: "time:day"
    query = build(site, from, to, metrics: [:visitors], dimensions: [dimension])

    by_bucket =
      Map.new(Plausible.Stats.query(site, query).results, fn %{dimensions: [d], metrics: [v]} ->
        {String.slice(to_string(d), 0, 10), v || 0}
      end)

    from
    |> date_buckets(to, unit)
    |> Enum.map(fn date ->
      %{interval: date, visitors: Map.get(by_bucket, Date.to_iso8601(date), 0)}
    end)
    |> case do
      # a chart needs two points; a site that started this month has one
      [one] -> [one, one]
      list -> list
    end
  end

  defp date_buckets(from, to, :day), do: Enum.to_list(Date.range(from, to))

  defp date_buckets(from, to, :month) do
    last = Date.beginning_of_month(to)

    Stream.iterate(Date.beginning_of_month(from), &Date.shift(&1, month: 1))
    |> Enum.take_while(&(Date.compare(&1, last) != :gt))
  end

  # sums the per-site charts point by point, aligned at the end (today),
  # since for "all time" sites start at different months
  defp combine_intervals(stats) do
    lists = Enum.map(stats, & &1.intervals)
    len = lists |> Enum.map(&length/1) |> Enum.max(fn -> 2 end)

    lists
    |> Enum.map(fn list -> List.duplicate(%{visitors: 0}, len - length(list)) ++ list end)
    |> Enum.zip_with(fn points ->
      %{
        interval: points |> Enum.map(&Map.get(&1, :interval)) |> Enum.find(&(not is_nil(&1))),
        visitors: points |> Enum.map(& &1.visitors) |> Enum.sum()
      }
    end)
    |> case do
      [] -> [%{visitors: 0}, %{visitors: 0}]
      [one] -> [one, one]
      list -> list
    end
  end

  defp views_per_visit(%{visits: 0}), do: 0.0
  defp views_per_visit(%{pageviews: pv, visits: v}), do: Float.round(pv / v, 2)

  defp pct(_current, previous) when is_nil(previous) or previous == 0, do: 0
  defp pct(current, previous), do: round((current - previous) / previous * 100)

  # same rule as Plausible's own 24h cards
  defp card_change(0, 0), do: 0

  defp card_change(current, previous) do
    Plausible.Stats.Compare.percent_change(if(previous == 0, do: nil, else: previous), current) ||
      100
  end
end
