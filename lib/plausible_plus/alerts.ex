defmodule PlausiblePlus.Alerts do
  @moduledoc """
  Plausible Plus: Slack alerts per team, checked every hour by
  `PlausiblePlus.Workers.SlackAlerts`.

    * tracking stopped: no pageviews for 3 hours on a site that usually
      gets some in that time of day (and a message when it is back)
    * traffic spike: the last hour had at least 3x the usual visitors
    * traffic drop: the last 24 hours had at most half the usual visitors

  "Usual" is the average of the same time window on the 7 days before.
  Small sites are skipped (see the thresholds below), so a quiet night does
  not trigger anything.
  """

  import Ecto.Query
  require Logger

  alias Plausible.{ClickhouseRepo, Repo}

  @kinds ~w(tracking_stopped traffic_drop traffic_spike)a

  # thresholds
  @stopped_hours 3
  @stopped_min_expected 6
  @spike_min_visitors 30
  @spike_factor 3
  @drop_min_usual 50
  @drop_factor 0.5
  @spike_repeat_hours 12
  @drop_repeat_hours 24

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
      |> Enum.count(fn {kind, site, text, active?} ->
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
  # [{kind, site, slack_text, active?}]
  def findings(site, hourly, daily, state, now) do
    case history_days(site, now) do
      [] ->
        []

      days ->
        [
          stopped(site, hourly, state, days),
          spike(site, hourly, state, now, days),
          drop(site, daily, state, now, days)
        ]
        |> Enum.reject(&is_nil/1)
    end
  end

  # the days before that are fully covered by this site's own tracking data
  # (imported data has no hours), so "usual" is not watered down for new sites
  defp history_days(site, now) do
    case Map.get(site, :native_stats_start_at) do
      nil ->
        Enum.to_list(1..7)

      start ->
        Enum.filter(1..7, fn day ->
          NaiveDateTime.compare(NaiveDateTime.add(now, -(day + 1) * 24, :hour), start) != :lt
        end)
    end
  end

  defp pageviews(hourly, hour), do: get_in(hourly, [hour, :pageviews]) || 0
  defp visitors(hourly, hour), do: get_in(hourly, [hour, :visitors]) || 0

  # the same hours on each of the days before
  defp usual(days, fun) do
    (Enum.map(days, fun) |> Enum.sum()) / length(days)
  end

  defp stopped(site, hourly, state, days) do
    window = 0..@stopped_hours
    recent = Enum.sum(Enum.map(window, &pageviews(hourly, &1)))

    expected =
      usual(days, fn day -> Enum.sum(Enum.map(window, &pageviews(hourly, &1 + day * 24))) end)

    active? = get_in(state, [{site.id, :tracking_stopped}, :active]) == true

    cond do
      not active? and recent == 0 and expected >= @stopped_min_expected ->
        {:tracking_stopped, site,
         ":rotating_light: *#{site.domain}* has had no pageviews for #{@stopped_hours} hours. It usually gets about #{round(expected)} in that time. Please check that the tracking script is still on the site. #{link(site, "Open dashboard")}",
         true}

      active? and pageviews(hourly, 0) + pageviews(hourly, 1) > 0 ->
        {:tracking_back, site,
         ":white_check_mark: *#{site.domain}* is tracking again (#{pageviews(hourly, 0) + pageviews(hourly, 1)} pageviews since the last check).",
         false}

      true ->
        nil
    end
  end

  defp spike(site, hourly, state, now, days) do
    current = visitors(hourly, 1)
    expected = usual(days, fn day -> visitors(hourly, 1 + day * 24) end)

    if current >= @spike_min_visitors and current >= @spike_factor * max(expected, 1) and
         not recently_sent?(state, site, :traffic_spike, now, @spike_repeat_hours) do
      {:traffic_spike, site,
       ":chart_with_upwards_trend: Traffic spike on *#{site.domain}*: #{current} visitors in the last hour, usually about #{round(expected)}.#{top_source(site, now)} #{link(site, "Open dashboard")}",
       true}
    end
  end

  defp drop(site, daily, state, now, days) do
    current = Map.get(daily, 0, 0)
    expected = usual(days, fn day -> Map.get(daily, day, 0) end)

    if expected >= @drop_min_usual and current <= @drop_factor * expected and
         not recently_sent?(state, site, :traffic_drop, now, @drop_repeat_hours) do
      pct = round((1 - current / expected) * 100)

      {:traffic_drop, site,
       ":chart_with_downwards_trend: Traffic drop on *#{site.domain}*: #{current} visitors in the last 24 hours, usually about #{round(expected)} (#{pct}% fewer). #{link(site, "Open dashboard")}",
       true}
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
