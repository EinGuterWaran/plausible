defmodule PlausiblePlus.Alerts do
  @moduledoc """
  Plausible Plus: Slack alerts per team, checked every hour by
  `PlausiblePlus.Workers.SlackAlerts`.

    * tracking stopped: no pageviews for clearly longer than the longest
      quiet stretch of the past week (and a message when it is back)
    * traffic spike: the last hour had at least 3x the usual visitors
    * traffic drop: the last 24 hours had at most half the usual visitors,
      once per drop (no repeat until traffic has recovered)

  "Usual" is the median of the same time window on the 7 days before, so one
  unusual day (a launch, one person clicking through 40 pages) does not set
  the bar. A site needs 7 full days of its own tracking data before any alert.
  """

  import Ecto.Query
  require Logger

  alias Plausible.{ClickhouseRepo, Repo}

  @kinds ~w(tracking_stopped traffic_drop traffic_spike)a

  # thresholds
  @history_days 7
  # tracking stopped: quiet for at least 4 hours and 1.5x the longest quiet
  # stretch of the past week; sites that are often quiet for a whole day are skipped
  @stopped_min_hours 4
  @stopped_margin 1.5
  @stopped_max_usual_quiet 24
  @spike_min_visitors 30
  @spike_factor 3
  @spike_repeat_hours 12
  @drop_min_usual 50
  @drop_factor 0.5
  # a drop counts as over once the last 24 hours are back at 80% of usual
  @drop_recovered 0.8

  # ---------- settings ----------

  def kinds, do: @kinds

  def get(%{id: team_id}) do
    case Repo.query(
           """
           SELECT slack_webhook_url, tracking_stopped, traffic_drop, traffic_spike
           FROM plausible_plus.team_alerts WHERE team_id = $1
           """,
           [team_id]
         ) do
      {:ok, %{rows: [[url, stopped, drop, spike]]}} ->
        %{webhook_url: url, tracking_stopped: stopped, traffic_drop: drop, traffic_spike: spike}

      _ ->
        default()
    end
  rescue
    _ -> default()
  end

  defp default,
    do: %{webhook_url: nil, tracking_stopped: true, traffic_drop: true, traffic_spike: true}

  def valid_webhook?(url) when is_binary(url),
    do: String.starts_with?(String.trim(url), "https://hooks.slack.com/")

  def valid_webhook?(_), do: false

  def put_webhook(%{id: team_id}, url) do
    url = if url, do: String.trim(url)

    if is_nil(url) or valid_webhook?(url) do
      Repo.query(
        """
        INSERT INTO plausible_plus.team_alerts (team_id, slack_webhook_url, updated_at)
        VALUES ($1, $2, now())
        ON CONFLICT (team_id) DO UPDATE SET slack_webhook_url = EXCLUDED.slack_webhook_url, updated_at = now()
        """,
        [team_id, url]
      )

      :ok
    else
      {:error, "Please paste a Slack webhook URL. It starts with https://hooks.slack.com/"}
    end
  end

  def put_kind(%{id: team_id}, kind, on?) when kind in @kinds do
    column = Atom.to_string(kind)

    Repo.query(
      """
      INSERT INTO plausible_plus.team_alerts (team_id, #{column}, updated_at)
      VALUES ($1, $2, now())
      ON CONFLICT (team_id) DO UPDATE SET #{column} = EXCLUDED.#{column}, updated_at = now()
      """,
      [team_id, on?]
    )

    :ok
  end

  @doc "Shows only the start of a saved webhook URL (it works like a password)."
  def masked(nil), do: nil

  def masked(url) do
    case String.split(url, "/") do
      ["https:", "", host, "services", workspace | _] -> "https://#{host}/services/#{workspace}/…"
      _ -> "https://hooks.slack.com/…"
    end
  end

  def send_test(team) do
    case get(team) do
      %{webhook_url: nil} ->
        {:error, "Save a webhook URL first."}

      %{webhook_url: url} ->
        post(
          url,
          ":wave: Plausible alerts are connected for *#{Plausible.Teams.name(team)}*. You will get a message here when tracking stops, or traffic drops or spikes."
        )
    end
  end

  # ---------- checks ----------

  @doc "Runs all checks for every team with a webhook. Returns the number of messages sent."
  def run(now \\ NaiveDateTime.utc_now(:second)) do
    {:ok, %{rows: rows}} =
      Repo.query("""
      SELECT team_id, slack_webhook_url, tracking_stopped, traffic_drop, traffic_spike
      FROM plausible_plus.team_alerts WHERE slack_webhook_url IS NOT NULL
      """)

    rows
    |> Enum.map(fn [team_id, url, stopped, drop, spike] ->
      settings = %{tracking_stopped: stopped, traffic_drop: drop, traffic_spike: spike}
      check_team(team_id, url, settings, now)
    end)
    |> Enum.sum()
  end

  defp check_team(team_id, url, settings, now) do
    sites = Repo.all(from(s in Plausible.Site.regular(), where: s.team_id == ^team_id))

    if sites == [] do
      0
    else
      hourly = hourly(sites, now)
      daily = daily(sites, now)
      state = state(sites)

      sites
      |> Enum.flat_map(fn site ->
        findings(site, Map.get(hourly, site.id, %{}), Map.get(daily, site.id, %{}), state, now)
      end)
      |> Enum.filter(fn {kind, _site, _text, _active?} -> settings[base_kind(kind)] end)
      |> Enum.count(fn
        # state change without a message (e.g. a traffic drop that is over)
        {kind, site, nil, active?} ->
          save_state(site.id, base_kind(kind), active?, now)
          false

        {kind, site, text, active?} ->
          case post(url, text) do
            :ok ->
              save_state(site.id, base_kind(kind), active?, now)
              true

            {:error, reason} ->
              Logger.warning("[Plausible Plus] Slack alert failed: #{inspect(reason)}")
              false
          end
      end)
    end
  rescue
    error ->
      Logger.error("[Plausible Plus] alerts for team #{team_id} failed: #{inspect(error)}")
      0
  end

  defp base_kind(:tracking_back), do: :tracking_stopped
  defp base_kind(:traffic_drop_over), do: :traffic_drop
  defp base_kind(kind), do: kind

  # hours_ago 0 = the current (unfinished) hour
  defp hourly(sites, now) do
    ids = Enum.map(sites, & &1.id)
    from_time = NaiveDateTime.add(now, -8 * 24, :hour)

    from(e in "events_v2",
      where: e.site_id in ^ids,
      where: e.timestamp >= ^from_time and e.timestamp <= ^now,
      where: e.name == "pageview",
      group_by: [e.site_id, selected_as(:hours_ago)],
      select: %{
        site_id: e.site_id,
        hours_ago:
          selected_as(
            fragment(
              "toInt32(dateDiff('hour', toStartOfHour(?), toStartOfHour(?)))",
              e.timestamp,
              ^now
            ),
            :hours_ago
          ),
        pageviews: fragment("count()"),
        visitors: fragment("uniq(?)", e.user_id)
      }
    )
    |> PlausiblePlus.Bots.exclude(ids, from_time, now)
    |> ClickhouseRepo.all()
    |> Enum.group_by(& &1.site_id)
    |> Map.new(fn {id, rows} -> {id, Map.new(rows, &{&1.hours_ago, &1})} end)
  end

  # days_ago 0 = the last 24 hours, 1 = the 24 hours before, ...
  defp daily(sites, now) do
    ids = Enum.map(sites, & &1.id)
    from_time = NaiveDateTime.add(now, -8 * 24, :hour)

    from(e in "events_v2",
      where: e.site_id in ^ids,
      where: e.timestamp >= ^from_time and e.timestamp < ^now,
      where: e.name != "engagement",
      group_by: [e.site_id, selected_as(:days_ago)],
      select: %{
        site_id: e.site_id,
        days_ago:
          selected_as(
            fragment("toInt32(intDiv(dateDiff('second', ?, ?), 86400))", e.timestamp, ^now),
            :days_ago
          ),
        visitors: fragment("uniq(?)", e.user_id)
      }
    )
    |> PlausiblePlus.Bots.exclude(ids, from_time, now)
    |> ClickhouseRepo.all()
    |> Enum.group_by(& &1.site_id)
    |> Map.new(fn {id, rows} -> {id, Map.new(rows, &{&1.days_ago, &1.visitors})} end)
  end

  defp state(sites) do
    ids = Enum.map(sites, & &1.id)

    {:ok, %{rows: rows}} =
      Repo.query(
        "SELECT site_id, kind, active, sent_at FROM plausible_plus.alert_state WHERE site_id = ANY($1)",
        [ids]
      )

    Map.new(rows, fn [site_id, kind, active, sent_at] ->
      {{site_id, String.to_existing_atom(kind)}, %{active: active, sent_at: sent_at}}
    end)
  end

  defp save_state(site_id, kind, active?, now) do
    Repo.query(
      """
      INSERT INTO plausible_plus.alert_state (site_id, kind, active, sent_at)
      VALUES ($1, $2, $3, $4)
      ON CONFLICT (site_id, kind) DO UPDATE SET active = EXCLUDED.active, sent_at = EXCLUDED.sent_at
      """,
      [site_id, Atom.to_string(kind), active?, now]
    )
  end

  @doc false
  # [{kind, site, slack_text | nil, active?}]
  def findings(site, hourly, daily, state, now) do
    full_history? = length(history_days(site, now)) == @history_days

    [
      stopped(site, hourly, state, full_history?),
      full_history? && spike(site, hourly, state, now),
      drop(site, daily, state, full_history?)
    ]
    |> Enum.filter(&is_tuple/1)
  end

  # the days before that are fully covered by this site's own tracking data
  # (imported data has no hours), so new sites are not judged on a day or two
  defp history_days(site, now) do
    case Map.get(site, :native_stats_start_at) do
      nil ->
        []

      start ->
        Enum.filter(1..@history_days, fn day ->
          NaiveDateTime.compare(NaiveDateTime.add(now, -(day + 1) * 24, :hour), start) != :lt
        end)
    end
  end

  defp pageviews(hourly, hour), do: get_in(hourly, [hour, :pageviews]) || 0
  defp visitors(hourly, hour), do: get_in(hourly, [hour, :visitors]) || 0

  @doc false
  def median(values) do
    sorted = Enum.sort(values)
    n = length(sorted)

    if rem(n, 2) == 1,
      do: Enum.at(sorted, div(n, 2)),
      else: (Enum.at(sorted, div(n, 2) - 1) + Enum.at(sorted, div(n, 2))) / 2
  end

  # the same window on each of the 7 days before
  defp usual(fun), do: median(Enum.map(1..@history_days, fun))

  @doc false
  # full hours without a pageview, counting back from now (0 if the current hour has one)
  def quiet_hours(hourly) do
    Enum.find(0..(@history_days * 24), @history_days * 24 + 1, &(pageviews(hourly, &1) > 0))
    |> Kernel.-(1)
    |> max(0)
  end

  @doc false
  # the longest run of hours without a pageview in the 7 days before the last 24 hours
  def longest_quiet(hourly) do
    {longest, _run} =
      Enum.reduce(24..(24 * (@history_days + 1) - 1), {0, 0}, fn hour, {longest, run} ->
        run = if pageviews(hourly, hour) > 0, do: 0, else: run + 1
        {max(longest, run), run}
      end)

    longest
  end

  defp stopped(site, hourly, state, full_history?) do
    quiet = quiet_hours(hourly)
    usual_quiet = longest_quiet(hourly)
    threshold = max(@stopped_min_hours, ceil(usual_quiet * @stopped_margin))
    active? = get_in(state, [{site.id, :tracking_stopped}, :active]) == true

    cond do
      active? and pageviews(hourly, 0) + pageviews(hourly, 1) > 0 ->
        {:tracking_back, site,
         ":white_check_mark: *#{site.domain}* is tracking again (#{pageviews(hourly, 0) + pageviews(hourly, 1)} pageviews since the last check).",
         false}

      not active? and full_history? and usual_quiet <= @stopped_max_usual_quiet and
          quiet >= threshold ->
        {:tracking_stopped, site,
         ":rotating_light: *#{site.domain}* has had no pageviews for #{quiet} hours. In the past week it was never quiet for longer than #{usual_quiet} hours. Please check that the tracking script is still on the site. #{link(site, "Open dashboard")}",
         true}

      true ->
        nil
    end
  end

  defp spike(site, hourly, state, now) do
    current = visitors(hourly, 1)
    expected = usual(fn day -> visitors(hourly, 1 + day * 24) end)

    if current >= @spike_min_visitors and current >= @spike_factor * max(expected, 1) and
         not recently_sent?(state, site, :traffic_spike, now, @spike_repeat_hours) do
      {:traffic_spike, site,
       ":chart_with_upwards_trend: Traffic spike on *#{site.domain}*: #{current} visitors in the last hour, usually about #{round(expected)}.#{top_source(site, now)} #{link(site, "Open dashboard")}",
       true}
    end
  end

  defp drop(site, daily, state, full_history?) do
    current = Map.get(daily, 0, 0)
    expected = usual(fn day -> Map.get(daily, day, 0) end)
    active? = get_in(state, [{site.id, :traffic_drop}, :active]) == true

    cond do
      # one message per drop: it is over once traffic is back near usual
      # (or the lower level has become the new usual)
      active? ->
        if not full_history? or expected < @drop_min_usual or
             current >= @drop_recovered * expected,
           do: {:traffic_drop_over, site, nil, false}

      full_history? and expected >= @drop_min_usual and current <= @drop_factor * expected ->
        pct = round((1 - current / expected) * 100)

        {:traffic_drop, site,
         ":chart_with_downwards_trend: Traffic drop on *#{site.domain}*: #{current} visitors in the last 24 hours, usually about #{round(expected)} (#{pct}% fewer). #{link(site, "Open dashboard")}",
         true}

      true ->
        nil
    end
  end

  defp recently_sent?(state, site, kind, now, hours) do
    case get_in(state, [{site.id, kind}, :sent_at]) do
      nil -> false
      sent_at -> NaiveDateTime.diff(now, sent_at, :hour) < hours
    end
  end

  defp top_source(site, now) do
    from_time = NaiveDateTime.add(now, -1, :hour)

    source =
      from(s in "sessions_v2",
        where: s.site_id == ^site.id and s.start >= ^from_time,
        where: s.referrer_source != "",
        group_by: s.referrer_source,
        order_by: [desc: fragment("uniq(?)", s.user_id)],
        limit: 1,
        select: s.referrer_source
      )
      |> ClickhouseRepo.one()

    if source, do: " Top source: #{source}.", else: ""
  rescue
    _ -> ""
  end

  defp link(site, label) do
    "<#{PlausibleWeb.Endpoint.url()}/#{URI.encode_www_form(site.domain)}|#{label}>"
  end

  # ---------- Slack ----------

  def post(url, text) do
    case Req.post(url, json: %{text: text}, retry: false, receive_timeout: 10_000) do
      {:ok, %{status: 200}} ->
        :ok

      {:ok, %{status: status, body: body}} ->
        {:error, "Slack answered #{status}: #{inspect(body)}"}

      {:error, error} ->
        {:error, Exception.message(error)}
    end
  end
end
