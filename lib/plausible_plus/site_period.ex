defmodule PlausiblePlus.SitePeriod do
  @moduledoc """
  Plausible Plus: time range for the sites list (cards, "All sites" card and
  sorting by visitors). Plausible only shows the last 24 hours there; this
  adds 7 days, 30 days and 12 months. The choice is remembered per user in
  `plausible_plus.user_settings`.

  All ranges are rolling windows ending now and are compared with the window
  of the same length right before, like Plausible's own 24h numbers.
  """

  import Ecto.Query

  alias Plausible.{ClickhouseRepo, Repo}

  @options [
    {"24h", "Last 24 hours", "last 24h"},
    {"7d", "Last 7 days", "last 7 days"},
    {"30d", "Last 30 days", "last 30 days"},
    {"12mo", "Last 12 months", "last 12 months"}
  ]
  @default "24h"
  # charts keep the same width as Plausible's 24h chart (24 steps of 20)
  @chart_width 480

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

  # ---------- numbers ----------

  @doc """
  Per-site numbers for the cards, same shape as
  `Plausible.Stats.Clickhouse.last_24h_visitors_hourly_intervals/1`:
  `%{domain => %{intervals: [...], visitors: n, change: pct}}`, plus
  `:period_label` and `:tick` for the card.
  """
  def site_stats(sites, period, now \\ DateTime.utc_now())

  def site_stats([], _period, _now), do: %{}

  def site_stats(sites, "24h", now) do
    sites
    |> Plausible.Stats.Clickhouse.last_24h_visitors_hourly_intervals(
      now
      |> DateTime.to_naive()
      |> NaiveDateTime.truncate(:second)
    )
    |> Map.new(fn {domain, stats} -> {domain, Map.merge(stats, decoration("24h", stats))} end)
  end

  def site_stats(sites, period, now) do
    {from, to, prev_from} = window(period, now)
    tz = timezone(sites)
    unit = unit(period)
    buckets = buckets(from, to, unit, tz)

    current = totals(sites, from, to)
    previous = totals(sites, prev_from, from)
    by_bucket = bucketed(sites, from, to, unit, tz, true)

    Map.new(sites, fn site ->
      visitors = Map.get(current, site.id, 0)

      intervals =
        Enum.map(buckets, fn bucket ->
          %{interval: bucket, visitors: Map.get(by_bucket, {site.id, bucket}, 0)}
        end)

      stats = %{
        intervals: intervals,
        visitors: visitors,
        change:
          Plausible.Stats.Compare.percent_change(Map.get(previous, site.id), visitors) || 100
      }

      {site.domain, Map.merge(stats, decoration(period, stats))}
    end)
  end

  @doc "Visitors per site for the selected range (used for sorting)."
  def visitors(sites, period, now \\ DateTime.utc_now())
  def visitors([], _period, _now), do: %{}

  def visitors(sites, period, now) do
    {from, to, _prev_from} = window(period, now)
    totals = totals(sites, from, to)
    Map.new(sites, fn site -> {site.domain, Map.get(totals, site.id, 0)} end)
  end

  @doc "Chart points for a set of sites combined (the \"All sites\" card)."
  def combined_intervals(sites, period, now \\ DateTime.utc_now()) do
    {from, to, _prev_from} = window(period, now)
    tz = timezone(sites)
    unit = unit(period)
    by_bucket = bucketed(sites, from, to, unit, tz, false)

    from
    |> buckets(to, unit, tz)
    |> Enum.map(fn bucket -> %{interval: bucket, visitors: Map.get(by_bucket, bucket, 0)} end)
  end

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
    %{period_label: short_label(period), tick: tick(stats.intervals)}
  end

  defp unit("12mo"), do: :month
  defp unit("24h"), do: :hour
  defp unit(_), do: :day

  defp timezone([site | _]), do: site.timezone || "Etc/UTC"
  defp timezone(_), do: "Etc/UTC"

  defp base_query(sites, from, to) do
    cutoff =
      Enum.reduce(sites, dynamic(false), fn
        %{native_stats_start_at: nil} = site, acc ->
          dynamic([e], ^acc or e.site_id == ^site.id)

        site, acc ->
          dynamic(
            [e],
            ^acc or (e.site_id == ^site.id and e.timestamp >= ^site.native_stats_start_at)
          )
      end)

    from(e in "events_v2",
      where: e.site_id in ^Enum.map(sites, & &1.id),
      where: e.name != "engagement",
      where: e.timestamp >= ^DateTime.to_naive(from) and e.timestamp < ^DateTime.to_naive(to),
      where: ^cutoff
    )
  end

  defp totals(sites, from, to) do
    q = base_query(sites, from, to)

    from(e in q,
      group_by: e.site_id,
      select: {e.site_id, fragment("toUInt64(uniq(?))", e.user_id)}
    )
    |> ClickhouseRepo.all()
    |> Map.new()
  end

  defp bucketed(sites, from, to, unit, tz, per_site?) do
    q = base_query(sites, from, to)

    q =
      case {unit, per_site?} do
        {:hour, true} ->
          from(e in q,
            group_by: [e.site_id, selected_as(:b)],
            select: %{
              s: e.site_id,
              b: selected_as(fragment("toStartOfHour(?)", e.timestamp), :b),
              v: fragment("toUInt64(uniq(?))", e.user_id)
            }
          )

        {:hour, false} ->
          from(e in q,
            group_by: selected_as(:b),
            select: %{
              b: selected_as(fragment("toStartOfHour(?)", e.timestamp), :b),
              v: fragment("toUInt64(uniq(?))", e.user_id)
            }
          )

        {:day, true} ->
          from(e in q,
            group_by: [e.site_id, selected_as(:b)],
            select: %{
              s: e.site_id,
              b: selected_as(fragment("toDate(?, ?)", e.timestamp, ^tz), :b),
              v: fragment("toUInt64(uniq(?))", e.user_id)
            }
          )

        {:day, false} ->
          from(e in q,
            group_by: selected_as(:b),
            select: %{
              b: selected_as(fragment("toDate(?, ?)", e.timestamp, ^tz), :b),
              v: fragment("toUInt64(uniq(?))", e.user_id)
            }
          )

        {:month, true} ->
          from(e in q,
            group_by: [e.site_id, selected_as(:b)],
            select: %{
              s: e.site_id,
              b: selected_as(fragment("toStartOfMonth(toDate(?, ?))", e.timestamp, ^tz), :b),
              v: fragment("toUInt64(uniq(?))", e.user_id)
            }
          )

        {:month, false} ->
          from(e in q,
            group_by: selected_as(:b),
            select: %{
              b: selected_as(fragment("toStartOfMonth(toDate(?, ?))", e.timestamp, ^tz), :b),
              v: fragment("toUInt64(uniq(?))", e.user_id)
            }
          )
      end

    q
    |> ClickhouseRepo.all()
    |> Map.new(fn row ->
      key = normalize(row.b)
      if per_site?, do: {{row.s, key}, row.v}, else: {key, row.v}
    end)
  end

  defp normalize(%NaiveDateTime{} = dt), do: %{dt | minute: 0, second: 0, microsecond: {0, 0}}
  defp normalize(%Date{} = d), do: d
  defp normalize(other), do: other

  defp buckets(from, to, :hour, _tz) do
    start = from |> DateTime.to_naive() |> normalize()
    hours = div(DateTime.diff(to, from), 3600)
    for offset <- 0..hours, do: NaiveDateTime.add(start, offset * 3600, :second)
  end

  defp buckets(from, to, :day, tz) do
    Date.range(local_date(from, tz), local_date(to, tz)) |> Enum.to_list()
  end

  defp buckets(from, to, :month, tz) do
    first = from |> local_date(tz) |> Date.beginning_of_month()
    last = to |> local_date(tz) |> Date.beginning_of_month()

    Stream.iterate(first, &Date.shift(&1, month: 1))
    |> Enum.take_while(&(Date.compare(&1, last) != :gt))
  end

  defp local_date(dt, tz) do
    case DateTime.shift_zone(dt, tz) do
      {:ok, local} -> DateTime.to_date(local)
      _ -> DateTime.to_date(dt)
    end
  end
end
