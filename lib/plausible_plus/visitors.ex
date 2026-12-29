defmodule PlausiblePlus.Visitors do
  @moduledoc """
  Plausible Plus: visitor log and visitor journey.

  The log has one row per visitor of the selected period (not per session), last seen
  first, with the same dashboard filters as the rest of the dashboard. Visitors are
  pseudonymous: the id is Plausible's daily rotating `user_id`, so the same person on two
  different days shows up as two different visitors.

  Segments:

    * `all`
    * `engaged`: at least 2 pageviews or at least 30 seconds on the site
    * `converted`: triggered one of the site's custom event goals. Page goals do not count,
      a goal like "Visit /" would turn everybody into a conversion.
  """

  import Ecto.Query

  alias Plausible.ClickhouseRepo
  alias Plausible.Stats.Base
  alias Plausible.Stats.SQL.QueryBuilder

  @default_limit 25
  @max_limit 100
  @trail_length 5
  @engaged_seconds 30
  @segments ~w(all engaged converted)

  def default_limit, do: @default_limit
  def segments, do: @segments

  @doc """
  Visitors of the query, last seen first:
  `%{visitors: [...], has_more: boolean, counts: %{all, engaged, converted}}`.
  `converted` is `nil` when the site has no custom event goals.
  Options: `limit`, `page` (starting at 1) and `segment`.
  """
  def list(site, query, opts \\ []) do
    limit = opts |> Keyword.get(:limit, @default_limit) |> min(@max_limit) |> max(1)
    page = opts |> Keyword.get(:page, 1) |> max(1)
    segment = Keyword.get(opts, :segment, "all")
    goals = event_goals(site)

    base = visitors_query(site, query, goals)

    rows =
      from(v in subquery(base),
        order_by: [desc: v.last_seen, desc: v.user_id],
        limit: ^(limit + 1),
        offset: ^((page - 1) * limit)
      )
      |> in_segment(segment)
      |> ClickhouseRepo.all()

    {page_rows, rest} = Enum.split(rows, limit)
    trails = trails(site, page_rows, goals)
    now = NaiveDateTime.utc_now()

    %{
      visitors:
        Enum.map(page_rows, fn row ->
          present_visitor(row, Map.get(trails, row.user_id), query.timezone, now)
        end),
      has_more: rest != [],
      # the counts belong to the period, they are only needed with the first page
      counts: if(page == 1, do: counts(base, goals))
    }
  end

  defp visitors_query(site, query, goals) do
    # Filters on pages, goals and properties are about events, for them the matching events are
    # joined. A session has one row per state change, outdated states are cancelled by a row with
    # sign -1: only the sum of the signs tells whether the current state matches the filters.
    all = query |> Base.query_sessions() |> QueryBuilder.join_events_if_needed(query)

    sessions =
      from(s in all,
        group_by: [s.user_id, s.session_id],
        having: fragment("sum(?) > 0", s.sign),
        select: %{
          user_id: s.user_id,
          session_id: s.session_id,
          start: fragment("min(?)", s.start),
          last_seen: fragment("max(?)", s.timestamp),
          duration: fragment("max(?)", s.duration),
          pageviews: fragment("argMax(?, ?)", s.pageviews, s.events),
          entry_page: fragment("argMax(?, ?)", s.entry_page, s.events),
          referrer_source: fragment("argMax(?, ?)", s.referrer_source, s.events),
          country_code: fragment("argMax(?, ?)", s.country_code, s.events),
          city_geoname_id: fragment("argMax(?, ?)", s.city_geoname_id, s.events),
          browser: fragment("argMax(?, ?)", s.browser, s.events),
          operating_system: fragment("argMax(?, ?)", s.operating_system, s.events),
          screen_size: fragment("argMax(?, ?)", s.screen_size, s.events)
        }
      )

    visitors =
      from(s in subquery(sessions),
        group_by: s.user_id,
        select: %{
          user_id: s.user_id,
          first_seen: fragment("min(?)", s.start),
          last_seen: fragment("max(?)", s.last_seen),
          visits: fragment("count()"),
          duration: fragment("sum(?)", s.duration),
          pageviews: fragment("sum(?)", s.pageviews),
          entry_page: fragment("argMin(?, ?)", s.entry_page, s.start),
          # the source of the first visit brought the visitor here
          referrer_source: fragment("argMin(?, ?)", s.referrer_source, s.start),
          country_code: fragment("argMin(?, ?)", s.country_code, s.start),
          city_geoname_id: fragment("argMin(?, ?)", s.city_geoname_id, s.start),
          browser: fragment("argMin(?, ?)", s.browser, s.start),
          operating_system: fragment("argMin(?, ?)", s.operating_system, s.start),
          screen_size: fragment("argMin(?, ?)", s.screen_size, s.start)
        }
      )

    names = Enum.map(goals, & &1.event_name)
    %{first: first, last: last} = query.utc_time_range

    converted =
      from(e in "events_v2",
        where: e.site_id == ^site.id and e.name in ^names,
        where: e.timestamp >= ^naive(first) and e.timestamp <= ^naive(last),
        group_by: e.user_id,
        select: %{user_id: e.user_id, n: fragment("count()")}
      )

    from(v in subquery(visitors),
      left_join: c in subquery(converted),
      on: v.user_id == c.user_id,
      select: %{
        user_id: v.user_id,
        first_seen: v.first_seen,
        last_seen: v.last_seen,
        visits: v.visits,
        duration: v.duration,
        pageviews: v.pageviews,
        entry_page: v.entry_page,
        referrer_source: v.referrer_source,
        country_code: v.country_code,
        city_geoname_id: v.city_geoname_id,
        browser: v.browser,
        operating_system: v.operating_system,
        screen_size: v.screen_size,
        conversions: fragment("ifNull(?, 0)", c.n)
      }
    )
  end

  defp in_segment(q, "engaged"),
    do: where(q, [v], v.pageviews >= 2 or v.duration >= ^@engaged_seconds or v.conversions > 0)

  defp in_segment(q, "converted"), do: where(q, [v], v.conversions > 0)
  defp in_segment(q, _), do: q

  defp counts(base, goals) do
    row =
      from(v in subquery(base),
        select: %{
          all: fragment("count()"),
          engaged:
            fragment(
              "countIf(? >= 2 OR ? >= ? OR ? > 0)",
              v.pageviews,
              v.duration,
              ^@engaged_seconds,
              v.conversions
            ),
          converted: fragment("countIf(? > 0)", v.conversions)
        }
      )
      |> ClickhouseRepo.one()

    if goals == [], do: %{row | converted: nil}, else: row
  end

  # What the visitors of this page of the list did: `%{user_id => %{trail, goals, steps}}`
  defp trails(_site, [], _goals), do: %{}

  defp trails(site, rows, goals) do
    ids = Enum.map(rows, & &1.user_id)
    from = rows |> Enum.map(& &1.first_seen) |> Enum.min(NaiveDateTime)
    to = rows |> Enum.map(& &1.last_seen) |> Enum.max(NaiveDateTime)
    goal_names = Map.new(goals, &{&1.event_name, Plausible.Goal.display_name(&1)})

    from(e in "events_v2",
      where: e.site_id == ^site.id and e.user_id in ^ids and e.name != "engagement",
      where: e.timestamp >= ^from and e.timestamp <= ^to,
      order_by: [asc: e.timestamp],
      limit: 5000,
      select: %{user_id: e.user_id, name: e.name, pathname: e.pathname}
    )
    |> ClickhouseRepo.all()
    |> Enum.group_by(& &1.user_id)
    |> Map.new(fn {id, events} -> {id, trail(events, goal_names)} end)
  end

  defp trail(events, goal_names) do
    # pages and goals in order; other custom events would only be noise in a single line
    steps =
      events
      |> Enum.flat_map(fn event ->
        cond do
          event.name == "pageview" -> [%{type: "page", label: event.pathname}]
          label = goal_names[event.name] -> [%{type: "goal", label: label}]
          true -> []
        end
      end)
      |> Enum.dedup()

    %{steps: shorten(steps), more: max(length(steps) - @trail_length, 0)}
  end

  # start and end of a long trail are more telling than its first pages
  defp shorten(steps) when length(steps) <= @trail_length, do: steps
  defp shorten(steps), do: Enum.take(steps, 2) ++ Enum.take(steps, -(@trail_length - 2))

  @doc """
  Everything a visitor did around `date`, grouped by visit, oldest first.
  Returns `nil` for an unknown visitor.
  """
  def journey(site, user_id, %Date{} = date, timezone) when is_integer(user_id) do
    # ids rotate daily, one day of margin covers visits around midnight and time zones
    from = NaiveDateTime.new!(Date.add(date, -1), ~T[00:00:00])
    to = NaiveDateTime.new!(Date.add(date, 2), ~T[00:00:00])

    events =
      from(e in "events_v2",
        where: e.site_id == ^site.id and e.user_id == ^user_id,
        where: e.timestamp >= ^from and e.timestamp < ^to,
        order_by: [asc: e.timestamp],
        limit: 2000,
        select: %{
          session_id: e.session_id,
          timestamp: e.timestamp,
          name: e.name,
          pathname: e.pathname,
          referrer: e.referrer,
          referrer_source: e.referrer_source,
          utm_source: e.utm_source,
          utm_medium: e.utm_medium,
          utm_campaign: e.utm_campaign,
          country_code: e.country_code,
          city_geoname_id: e.city_geoname_id,
          browser: e.browser,
          browser_version: e.browser_version,
          operating_system: e.operating_system,
          operating_system_version: e.operating_system_version,
          screen_size: e.screen_size,
          scroll_depth: e.scroll_depth,
          engagement_time: e.engagement_time,
          prop_keys: field(e, :"meta.key"),
          prop_values: field(e, :"meta.value")
        }
      )
      |> ClickhouseRepo.all()

    case Enum.reject(events, &(&1.name == "engagement")) do
      [] ->
        nil

      [first | _] = visible ->
        goals = Map.new(event_goals(site), &{&1.event_name, Plausible.Goal.display_name(&1)})

        visits =
          events
          |> Enum.chunk_by(& &1.session_id)
          |> Enum.map(&present_visit(&1, goals, timezone))
          |> Enum.reject(&(&1.events == []))

        last = List.last(events)

        %{
          id: Integer.to_string(user_id),
          first_seen: local_time(first.timestamp, timezone),
          last_seen: local_time(last.timestamp, timezone),
          online: online?(last.timestamp, NaiveDateTime.utc_now()),
          pageviews: Enum.count(visible, &(&1.name == "pageview")),
          country_code: country_code(first.country_code),
          country: country_name(first.country_code),
          city: city_name(first.city_geoname_id),
          browser: versioned(first.browser, first.browser_version),
          browser_name: blank_to_nil(first.browser),
          os: versioned(first.operating_system, first.operating_system_version),
          os_name: blank_to_nil(first.operating_system),
          device: blank_to_nil(first.screen_size),
          visits: visits
        }
    end
  end

  def journey(_site, _user_id, _date, _timezone), do: nil

  defp present_visit(events, goals, timezone) do
    first = List.first(events)
    last = List.last(events)
    {engagements, visible} = Enum.split_with(events, &(&1.name == "engagement"))

    %{
      started_at: local_time(first.timestamp, timezone),
      duration: NaiveDateTime.diff(last.timestamp, first.timestamp, :second),
      source: blank_to_nil(first.referrer_source),
      referrer: blank_to_nil(first.referrer),
      campaign:
        [first.utm_source, first.utm_medium, first.utm_campaign]
        |> Enum.reject(&(&1 == ""))
        |> Enum.join(" / ")
        |> blank_to_nil(),
      events:
        visible
        |> Enum.with_index()
        |> Enum.map(fn {event, i} ->
          present_event(event, Enum.drop(visible, i + 1), engagements, goals, timezone)
        end)
    }
  end

  defp present_event(event, later, engagements, goals, timezone) do
    page? = event.name == "pageview"

    # engagement events after this pageview and before the same page is opened again
    engagement =
      if page? do
        until = Enum.find(later, &(&1.name == "pageview" and &1.pathname == event.pathname))

        Enum.filter(engagements, fn e ->
          e.pathname == event.pathname and
            NaiveDateTime.compare(e.timestamp, event.timestamp) != :lt and
            (is_nil(until) or NaiveDateTime.compare(e.timestamp, until.timestamp) != :gt)
        end)
      else
        []
      end

    %{
      time: local_time(event.timestamp, timezone),
      type: if(page?, do: "page", else: if(goals[event.name], do: "goal", else: "event")),
      name: goals[event.name] || event.name,
      pathname: event.pathname,
      seconds: seconds_on_page(engagement),
      scroll_depth: scroll_depth(engagement),
      props:
        if(page?,
          do: [],
          else:
            event.prop_keys
            |> Enum.zip(event.prop_values)
            |> Enum.map(fn {key, value} -> %{key: key, value: value} end)
        )
    }
  end

  defp seconds_on_page([]), do: nil

  defp seconds_on_page(engagements),
    do: engagements |> Enum.map(& &1.engagement_time) |> Enum.sum() |> div(1000)

  # 255 is Plausible's marker for "not measured"
  defp scroll_depth(engagements) do
    engagements
    |> Enum.map(& &1.scroll_depth)
    |> Enum.filter(&(&1 <= 100))
    |> Enum.max(fn -> nil end)
  end

  @doc "Parses a visitor id. Returns `:error` for anything but an unsigned 64-bit integer."
  def parse_id(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} when int >= 0 and int < 18_446_744_073_709_551_616 -> {:ok, int}
      _ -> :error
    end
  end

  def parse_id(_), do: :error

  @doc "The site's custom event goals."
  def event_goals(site),
    do: site |> Plausible.Goals.for_site() |> Enum.filter(&is_binary(&1.event_name))

  defp present_visitor(row, trail, timezone, now) do
    trail = trail || %{steps: [], more: 0}

    %{
      # as text, JavaScript numbers are too small for 64 bits
      id: Integer.to_string(row.user_id),
      first_seen: local_time(row.first_seen, timezone),
      last_seen: local_time(row.last_seen, timezone),
      seconds_ago: max(NaiveDateTime.diff(now, row.last_seen, :second), 0),
      online: online?(row.last_seen, now),
      visits: row.visits,
      duration: row.duration,
      pageviews: row.pageviews,
      converted: row.conversions > 0,
      steps: trail.steps,
      more_steps: trail.more,
      source: blank_to_nil(row.referrer_source),
      country_code: country_code(row.country_code),
      country: country_name(row.country_code),
      city: city_name(row.city_geoname_id),
      browser: blank_to_nil(row.browser),
      os: blank_to_nil(row.operating_system),
      device: blank_to_nil(row.screen_size)
    }
  end

  # the same 5 minutes as Plausible's "current visitors"
  defp online?(last_seen, now), do: NaiveDateTime.diff(now, last_seen, :second) <= 300

  def country_code(code), do: code |> to_string() |> String.trim(<<0>>) |> blank_to_nil()

  def country_name(code) do
    with code when is_binary(code) <- country_code(code),
         %{name: name} <- Location.get_country(code) do
      name
    else
      _ -> country_code(code)
    end
  end

  def city_name(id) when is_integer(id) and id > 0 do
    case Location.get_city(id) do
      %{name: name} -> name
      _ -> nil
    end
  end

  def city_name(_), do: nil

  defp versioned("", _), do: nil
  defp versioned(name, ""), do: name
  defp versioned(name, version), do: "#{name} #{version}"

  defp naive(%DateTime{} = dt),
    do: dt |> DateTime.shift_zone!("Etc/UTC") |> DateTime.to_naive()

  defp local_time(%NaiveDateTime{} = naive, timezone) do
    naive
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.shift_zone!(timezone)
    |> DateTime.to_naive()
    |> NaiveDateTime.truncate(:second)
    |> NaiveDateTime.to_iso8601()
  end

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value
end
