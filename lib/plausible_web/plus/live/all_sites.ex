defmodule PlausibleWeb.Plus.Live.AllSites do
  @moduledoc """
  Plausible Plus: "All sites" summary on the sites page (Community Edition).

  Runs Plausible's own stats engine over all sites of the current team at once
  (via `consolidated_site_ids`), so the numbers use the same definitions as the dashboards.
  """
  use PlausibleWeb, :live_component

  import Ecto.Query
  alias Plausible.Stats.{Query, QueryBuilder}

  @periods [
    {"day", "Today"},
    {"7d", "Last 7 days"},
    {"30d", "Last 30 days"},
    {"month", "Month to date"}
  ]
  @metrics [:visitors, :visits, :pageviews, :bounce_rate, :visit_duration]

  def update(assigns, socket) do
    socket =
      socket
      |> assign(assigns)
      |> assign_new(:period, fn -> "30d" end)
      |> load()

    {:ok, socket}
  end

  def handle_event("set-period", %{"period" => period}, socket) do
    period = if period in Enum.map(@periods, &elem(&1, 0)), do: period, else: "30d"
    {:noreply, socket |> assign(period: period) |> load()}
  end

  def render(assigns) do
    assigns = assign(assigns, periods: @periods)

    ~H"""
    <div>
      <div :if={@stats} class="mt-6 bg-white dark:bg-gray-900 rounded-md shadow-sm p-6">
        <div class="flex flex-wrap items-center justify-between gap-4 mb-5">
          <div class="flex items-baseline gap-2">
            <h3 class="text-gray-900 font-medium text-md sm:text-lg leading-[22px] dark:text-gray-100">
              All sites
            </h3>
            <span class="text-sm text-gray-500 dark:text-gray-400">
              {@site_count} sites combined
            </span>
          </div>
          <div class="flex items-center gap-1">
            <button
              :for={{value, label} <- @periods}
              phx-click="set-period"
              phx-value-period={value}
              phx-target={@myself}
              class={[
                "text-sm px-2.5 py-1 rounded-md transition-colors duration-150",
                if(value == @period,
                  do: "bg-gray-100 dark:bg-gray-750 font-medium text-gray-900 dark:text-gray-100",
                  else:
                    "text-gray-500 dark:text-gray-400 hover:text-gray-900 dark:hover:text-gray-100"
                )
              ]}
            >
              {label}
            </button>
          </div>
        </div>
        <div class="flex flex-wrap gap-x-10 gap-y-4 mb-5">
          <div :for={{label, key, format} <- metric_rows()}>
            <div class="text-xs font-bold tracking-wide text-gray-500 uppercase dark:text-gray-400 whitespace-nowrap">
              {label}
            </div>
            <div class="flex items-center gap-2">
              <span class="text-lg sm:text-xl font-bold text-gray-900 dark:text-gray-100">
                {format.(@stats.current[key])}
              </span>
              <PlausibleWeb.Live.Sites.percentage_change
                :if={key in [:visitors, :visits, :pageviews] and @stats.change[key] != nil}
                change={@stats.change[key]}
              />
            </div>
          </div>
        </div>
        <span :if={length(@stats.series) > 1} class="block text-indigo-500">
          <PlausibleWeb.Live.Components.Visitors.chart
            intervals={@stats.series}
            height={70}
            tick={div(1000, max(length(@stats.series) - 1, 1))}
          />
        </span>
      </div>
    </div>
    """
  end

  defp metric_rows do
    [
      {"Unique visitors", :visitors, &PlausibleWeb.StatsView.large_number_format/1},
      {"Total visits", :visits, &PlausibleWeb.StatsView.large_number_format/1},
      {"Total pageviews", :pageviews, &PlausibleWeb.StatsView.large_number_format/1},
      {"Bounce rate", :bounce_rate, &"#{&1}%"},
      {"Visit duration", :visit_duration, &duration/1}
    ]
  end

  defp duration(nil), do: "0s"

  defp duration(seconds) do
    seconds = round(seconds)
    if seconds >= 60, do: "#{div(seconds, 60)}m #{rem(seconds, 60)}s", else: "#{seconds}s"
  end

  defp load(socket) do
    team = socket.assigns[:current_team]

    sites =
      if team,
        do:
          from(s in Plausible.Site,
            where: s.team_id == ^team.id and s.consolidated == false,
            order_by: s.id
          )
          |> Plausible.Repo.all(),
        else: []

    if length(sites) < 2 do
      assign(socket, stats: nil, site_count: length(sites))
    else
      assign(socket, stats: compute(sites, socket.assigns.period), site_count: length(sites))
    end
  rescue
    error ->
      require Logger
      Logger.error("[Plausible Plus] All sites summary failed: #{inspect(error)}")
      assign(socket, stats: nil, site_count: 0)
  end

  def compute([site | _] = sites, period) do
    ids = Enum.map(sites, & &1.id)
    today = DateTime.now!(site.timezone) |> DateTime.to_date()
    {from, to} = range(period, today)
    days = Date.diff(to, from) + 1
    {prev_from, prev_to} = {Date.add(from, -days), Date.add(from, -1)}

    current = aggregate(site, ids, from, to)
    previous = aggregate(site, ids, prev_from, prev_to)

    %{
      current: current,
      change: Map.new([:visitors, :visits, :pageviews], &{&1, change(current[&1], previous[&1])}),
      series: series(site, ids, from, to, period)
    }
  end

  defp range("day", today), do: {today, today}
  defp range("7d", today), do: {Date.add(today, -7), Date.add(today, -1)}
  defp range("month", today), do: {Date.beginning_of_month(today), today}
  defp range(_, today), do: {Date.add(today, -30), Date.add(today, -1)}

  defp build_query(site, ids, from, to, opts) do
    site
    |> QueryBuilder.build!(
      [input_date_range: {:date_range, from, to}, metrics: Keyword.get(opts, :metrics, @metrics)] ++
        Keyword.take(opts, [:dimensions])
    )
    |> Query.set(consolidated_site_ids: ids)
  end

  defp aggregate(site, ids, from, to) do
    %{results: results} = Plausible.Stats.query(site, build_query(site, ids, from, to, []))

    metrics =
      case results do
        [%{metrics: values} | _] -> values
        _ -> List.duplicate(0, length(@metrics))
      end

    @metrics |> Enum.zip(metrics) |> Map.new(fn {k, v} -> {k, v || 0} end)
  end

  defp series(site, ids, from, to, period) do
    dimension = if period == "day", do: "time:hour", else: "time:day"

    %{results: results} =
      Plausible.Stats.query(
        site,
        build_query(site, ids, from, to, metrics: [:visitors], dimensions: [dimension])
      )

    Enum.map(results, fn %{metrics: [visitors]} -> %{visitors: visitors || 0} end)
  end

  defp change(_current, previous) when is_nil(previous) or previous == 0, do: nil
  defp change(current, previous), do: round((current - previous) / previous * 100)
end
