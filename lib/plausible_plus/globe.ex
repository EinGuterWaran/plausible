defmodule PlausiblePlus.Globe do
  @moduledoc """
  Plausible Plus: data for the globe.

  One call returns the visitors and their events of the last hours. The dashboard shows the
  last 5 minutes as "live" and replays the rest, so moving through time needs no further
  requests. Later calls pass `since` and only get what is new.

  Works for a single site and for the "All sites" view (events then carry their site).
  """

  import Ecto.Query

  alias Plausible.ClickhouseRepo
  alias PlausiblePlus.{GeoPoints, Visitors}

  @hours 24
  @max_events 20_000

  def hours, do: @hours

  @doc "Options: `since` (unix seconds)."
  def snapshot(site, opts \\ []) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
    oldest = NaiveDateTime.add(now, -@hours * 3600, :second)
    sites = sites(site)
    ids = Map.keys(sites)
    goals = goal_names(ids)

    # one minute of overlap: events are written in batches and can arrive a bit late
    from =
      case Keyword.get(opts, :since) do
        since when is_integer(since) ->
          since
          |> Kernel.-(60)
          |> DateTime.from_unix!()
          |> DateTime.to_naive()
          |> then(&Enum.max([&1, oldest], NaiveDateTime))

        _ ->
          oldest
      end

    rows =
      from(e in "events_v2",
        where: e.site_id in ^ids and e.name != "engagement",
        where: e.timestamp >= ^from and e.timestamp <= ^now,
        order_by: [desc: e.timestamp],
        limit: @max_events,
        select: %{
          site_id: e.site_id,
          user_id: e.user_id,
          timestamp: e.timestamp,
          name: e.name,
          pathname: e.pathname,
          source: e.referrer_source,
          country_code: e.country_code,
          city_geoname_id: e.city_geoname_id,
          browser: e.browser,
          operating_system: e.operating_system,
          screen_size: e.screen_size
        }
      )
      |> PlausiblePlus.Bots.exclude(ids, from, now)
      |> ClickhouseRepo.all()
      |> Enum.reverse()

    %{
      now: unix(now),
      hours: @hours,
      sites: if(Plausible.Sites.consolidated?(site), do: Map.values(sites), else: []),
      visitors: rows |> Enum.uniq_by(&{&1.site_id, &1.user_id}) |> Enum.map(&visitor(&1, sites)),
      events:
        Enum.map(rows, fn row ->
          %{
            v: visitor_key(row),
            t: unix(row.timestamp),
            type: event_type(row, goals),
            label: event_label(row, goals)
          }
        end)
    }
  end

  defp sites(site) do
    ids =
      if Plausible.Sites.consolidated?(site),
        do: PlausiblePlus.ConsolidatedView.site_ids(site),
        else: [site.id]

    from(s in Plausible.Site, where: s.id in ^ids, select: {s.id, s.domain})
    |> Plausible.Repo.all()
    |> Map.new()
  end

  # {site_id, event_name} => goal name
  defp goal_names(ids) do
    from(g in Plausible.Goal, where: g.site_id in ^ids and not is_nil(g.event_name))
    |> Plausible.Repo.all()
    |> Map.new(&{{&1.site_id, &1.event_name}, Plausible.Goal.display_name(&1)})
  end

  defp visitor(row, sites) do
    point = GeoPoints.locate(row.city_geoname_id, Visitors.country_code(row.country_code))

    %{
      key: visitor_key(row),
      id: Integer.to_string(row.user_id),
      site: sites[row.site_id],
      lat: point && elem(point, 0),
      lng: point && elem(point, 1),
      approximate: is_nil(point) or elem(point, 2) == :country,
      country_code: Visitors.country_code(row.country_code),
      country: Visitors.country_name(row.country_code),
      city: Visitors.city_name(row.city_geoname_id),
      source: blank_to_nil(row.source),
      browser: blank_to_nil(row.browser),
      os: blank_to_nil(row.operating_system),
      device: blank_to_nil(row.screen_size)
    }
  end

  defp visitor_key(row), do: "#{row.site_id}-#{row.user_id}"

  defp event_type(%{name: "pageview"}, _), do: "page"
  defp event_type(row, goals), do: if(goals[{row.site_id, row.name}], do: "goal", else: "event")

  defp event_label(%{name: "pageview"} = row, _), do: row.pathname
  defp event_label(row, goals), do: goals[{row.site_id, row.name}] || row.name

  defp unix(naive), do: naive |> DateTime.from_naive!("Etc/UTC") |> DateTime.to_unix()

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value
end
