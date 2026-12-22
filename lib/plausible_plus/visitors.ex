defmodule PlausiblePlus.Visitors do
  @moduledoc """
  Plausible Plus: visitor log and session journey.

  The visitor log lists the sessions of the selected period, newest first, with the same
  dashboard filters as the rest of the dashboard. Visitors are pseudonymous: the `visitor`
  value is the short hex form of Plausible's daily rotating `user_id`, so the same person
  on two different days shows up as two different visitors.

  The journey of a session is the chronological list of its pageviews and custom events.
  """

  import Ecto.Query

  alias Plausible.ClickhouseRepo
  alias Plausible.Stats.Base

  @default_limit 50
  @max_limit 200

  def default_limit, do: @default_limit

  @doc """
  Sessions of the query, newest first. Returns `%{sessions: [...], has_more: boolean}`.
  Takes `limit` and `page` (starting at 1) in `opts`.
  """
  def list_sessions(query, opts \\ []) do
    limit = opts |> Keyword.get(:limit, @default_limit) |> min(@max_limit) |> max(1)
    page = opts |> Keyword.get(:page, 1) |> max(1)

    rows =
      from(s in Base.query_sessions(query),
        where: s.sign == 1,
        group_by: s.session_id,
        order_by: [desc: fragment("max(?)", s.start), desc: s.session_id],
        limit: ^(limit + 1),
        offset: ^((page - 1) * limit),
        select: %{
          session_id: s.session_id,
          user_id: fragment("argMax(?, ?)", s.user_id, s.events),
          start: fragment("min(?)", s.start),
          duration: fragment("argMax(?, ?)", s.duration, s.events),
          pageviews: fragment("argMax(?, ?)", s.pageviews, s.events),
          events: fragment("argMax(?, ?)", s.events, s.events),
          entry_page: fragment("argMax(?, ?)", s.entry_page, s.events),
          exit_page: fragment("argMax(?, ?)", s.exit_page, s.events),
          referrer_source: fragment("argMax(?, ?)", s.referrer_source, s.events),
          country_code: fragment("argMax(?, ?)", s.country_code, s.events),
          browser: fragment("argMax(?, ?)", s.browser, s.events),
          operating_system: fragment("argMax(?, ?)", s.operating_system, s.events),
          screen_size: fragment("argMax(?, ?)", s.screen_size, s.events)
        }
      )
      |> ClickhouseRepo.all()

    {page_rows, rest} = Enum.split(rows, limit)

    %{
      sessions: Enum.map(page_rows, &present_session(&1, query.timezone)),
      has_more: rest != []
    }
  end

  @doc """
  The chronological events of one session of the site. Returns `nil` for an unknown session.
  """
  def journey(site, session_id, timezone) when is_integer(session_id) do
    events =
      from(e in "events_v2",
        where: e.site_id == ^site.id and e.session_id == ^session_id,
        order_by: [asc: e.timestamp],
        limit: 1000,
        select: %{
          timestamp: e.timestamp,
          name: e.name,
          hostname: e.hostname,
          pathname: e.pathname,
          referrer: e.referrer
        }
      )
      |> ClickhouseRepo.all()

    case events do
      [] ->
        nil

      [first | _] ->
        %{
          session_id: Integer.to_string(session_id),
          started_at: local_time(first.timestamp, timezone),
          events:
            events
            |> Enum.with_index()
            |> Enum.map(fn {event, index} -> present_event(event, index, events, timezone) end)
        }
    end
  end

  def journey(_site, _session_id, _timezone), do: nil

  @doc "Parses a session id param. Returns `:error` for anything but an unsigned 64-bit integer."
  def parse_session_id(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} when int >= 0 and int < 18_446_744_073_709_551_616 -> {:ok, int}
      _ -> :error
    end
  end

  def parse_session_id(_), do: :error

  defp present_session(row, timezone) do
    %{
      session_id: Integer.to_string(row.session_id),
      visitor: visitor_label(row.user_id),
      started_at: local_time(row.start, timezone),
      duration: row.duration,
      pageviews: row.pageviews,
      events: row.events,
      entry_page: row.entry_page,
      exit_page: row.exit_page,
      source: blank_to_nil(row.referrer_source),
      country_code: blank_to_nil(String.trim(to_string(row.country_code), <<0>>)),
      browser: blank_to_nil(row.browser),
      operating_system: blank_to_nil(row.operating_system),
      device: blank_to_nil(row.screen_size)
    }
  end

  defp present_event(event, index, events, timezone) do
    previous = if index > 0, do: Enum.at(events, index - 1)

    %{
      time: local_time(event.timestamp, timezone),
      seconds_since_previous:
        previous && NaiveDateTime.diff(event.timestamp, previous.timestamp, :second),
      name: event.name,
      pageview: event.name == "pageview",
      hostname: event.hostname,
      pathname: event.pathname,
      referrer: blank_to_nil(event.referrer)
    }
  end

  # Last 4 hex digits of the pseudonymous user id, e.g. "8F2A"
  defp visitor_label(user_id) when is_integer(user_id) do
    user_id |> Integer.to_string(16) |> String.pad_leading(4, "0") |> String.slice(-4, 4)
  end

  defp visitor_label(_), do: "0000"

  defp local_time(%NaiveDateTime{} = naive, timezone) do
    naive
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.shift_zone!(timezone)
    |> DateTime.to_naive()
    |> NaiveDateTime.to_iso8601()
  end

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value
end
