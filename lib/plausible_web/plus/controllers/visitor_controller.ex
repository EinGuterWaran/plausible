defmodule PlausibleWeb.Plus.VisitorController do
  @moduledoc """
  Plausible Plus: visitor log, visitor journey and globe for the dashboard (Community Edition).
  """
  use PlausibleWeb, :controller

  alias Plausible.Stats.Query
  alias PlausiblePlus.{Globe, Visitors}

  # Individual visitors are only for signed in members of the site's team: no public
  # dashboards, no shared links.
  plug(PlausibleWeb.Plugs.AuthorizeSiteAccess, [:owner, :admin, :editor, :viewer, :super_admin])

  # GET /api/stats/:domain/plus-visitors?page=1&limit=25&segment=all|engaged|converted
  # (+ the usual dashboard filter and period params)
  def index(conn, params) do
    site = conn.assigns.site
    query = Query.from(site, params)
    segment = if params["segment"] in Visitors.segments(), do: params["segment"], else: "all"

    result =
      Visitors.list(site, query,
        page: parse_positive_int(params["page"], 1),
        limit: parse_positive_int(params["limit"], Visitors.default_limit()),
        segment: segment
      )

    json(conn, result)
  end

  # GET /api/stats/:domain/plus-visitors/:visitor_id?date=2026-12-29
  def journey(conn, %{"visitor_id" => visitor_id} = params) do
    site = conn.assigns.site

    with {:ok, id} <- Visitors.parse_id(visitor_id),
         {:ok, date} <- Date.from_iso8601(to_string(params["date"])),
         %{} = journey <- Visitors.journey(site, id, date, site.timezone) do
      json(conn, journey)
    else
      _ -> conn |> put_status(404) |> json(%{error: "Visitor not found"})
    end
  end

  # GET /api/stats/:domain/plus-globe?since=1798545600 (also for "All sites")
  def globe(conn, params) do
    json(conn, Globe.snapshot(conn.assigns.site, since: parse_positive_int(params["since"], nil)))
  end

  defp parse_positive_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} when int > 0 and int < 10_000_000_000 -> int
      _ -> default
    end
  end

  defp parse_positive_int(_, default), do: default
end
