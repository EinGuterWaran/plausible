defmodule PlausiblePlus.SignupSource do
  @moduledoc """
  Plausible Plus: where did the person who just signed up come from?

  A project asks with the IP address and user agent of the signup request. Both are only used
  to compute Plausible's daily rotating visitor id and are not stored.

    * `exact`: a visit with that visitor id
    * `likely`: only for IPv6 addresses. When Plausible itself is only reachable over IPv4,
      it has seen the same person with another address, so the id cannot match. Then the one
      recent visitor with the same browser, system, device and country is meant. If there are
      several, there is no answer.

  The first visit with a source counts: who comes from Google and returns directly to sign up
  came from Google.
  """

  import Ecto.Query

  alias Plausible.ClickhouseRepo
  alias Plausible.Ingestion.{Event, Geolocation, Request}

  @recent_minutes 30
  @device_fields [
    :browser,
    :browser_version,
    :operating_system,
    :operating_system_version,
    :screen_size
  ]

  @doc "A map with match (exact or likely), source, campaign and entry_page, or nil"
  def find(site, ip, user_agent) do
    request = %Request{remote_ip: ip, user_agent: user_agent, hostname: site.domain}
    identity = Event.plus_identify(request, site.domain)

    # events are written in batches every few seconds, a quick signup can be faster
    lookup(site, ip, identity) ||
      (
        Process.sleep(Application.get_env(:plausible, :plus_signup_source_retry_ms, 6_000))
        lookup(site, ip, identity)
      )
  end

  defp lookup(site, ip, identity), do: exact(site, identity) || likely(site, ip, identity)

  defp exact(site, %{user_ids: ids}) do
    since = ago(48 * 60)

    from(s in visits(site, since), where: s.user_id in ^ids)
    |> ClickhouseRepo.all()
    |> present("exact")
  end

  defp likely(site, ip, %{device: %{browser: browser} = device}) when browser not in [nil, ""] do
    if String.contains?(ip, ":") do
      country = (Geolocation.lookup(ip) || %{})[:country_code]
      since = ago(@recent_minutes)

      candidates =
        from(s in visits(site, since), where: ^same_device(device, country))
        |> ClickhouseRepo.all()
        |> Enum.reject(&obvious_bot?/1)
        |> Enum.group_by(& &1.user_id)
        |> Map.values()

      case candidates do
        [visits] -> present(visits, "likely")
        _ -> nil
      end
    end
  end

  defp likely(_site, _ip, _identity), do: nil

  defp same_device(device, country) do
    condition =
      Enum.reduce(@device_fields, dynamic(true), fn name, acc ->
        value = device[name] || ""
        dynamic([s], ^acc and field(s, ^name) == ^value)
      end)

    if country, do: dynamic([s], ^condition and s.country_code == ^country), else: condition
  end

  # like PlausiblePlus.Bots: one pageview without a source and never anything after it
  defp obvious_bot?(visit),
    do: visit.source == "" and visit.pageviews <= 1 and visit.last_seen == visit.start

  # one row per visit that was active since then
  defp visits(site, since) do
    from(s in "sessions_v2",
      where: s.site_id == ^site.id and s.timestamp >= ^since,
      # the table is sorted by the start of the visit, this keeps the query small
      where: s.start >= ^NaiveDateTime.add(since, -1, :day),
      group_by: [s.user_id, s.session_id],
      select: %{
        user_id: s.user_id,
        start: fragment("min(?)", s.start),
        last_seen: fragment("max(?)", s.timestamp),
        pageviews: fragment("argMax(?, ?)", s.pageviews, s.events),
        entry_page: fragment("argMax(?, ?)", s.entry_page, s.events),
        source: fragment("argMax(?, ?)", s.referrer_source, s.events),
        campaign: fragment("argMax(?, ?)", s.utm_campaign, s.events)
      }
    )
  end

  defp present([], _match), do: nil

  defp present(visits, match) do
    visits = Enum.sort_by(visits, & &1.start, NaiveDateTime)
    visit = Enum.find(visits, hd(visits), &(&1.source != ""))

    %{
      match: match,
      source: blank_to_nil(visit.source),
      campaign: blank_to_nil(visit.campaign),
      entry_page: blank_to_nil(visit.entry_page)
    }
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp ago(minutes),
    do: NaiveDateTime.utc_now(:second) |> NaiveDateTime.add(-minutes, :minute)
end
