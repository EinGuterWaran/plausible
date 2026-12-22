defmodule PlausibleWeb.Plus.VisitorController do
  @moduledoc """
  Plausible Plus: visitor log and session journey for the dashboard (Community Edition).
  """
  use PlausibleWeb, :controller

  alias Plausible.Stats.Query
  alias PlausiblePlus.Visitors

  # Individual sessions are only for signed in members of the site's team: no public
  # dashboards, no shared links.
  plug(PlausibleWeb.Plugs.AuthorizeSiteAccess, [:owner, :admin, :editor, :viewer, :super_admin])

  # GET /api/stats/:domain/plus-visitors?page=1&limit=50 (+ the usual dashboard filter and period params)
  def index(conn, params) do
    site = conn.assigns.site
    query = Query.from(site, params)

    result =
      Visitors.list_sessions(query,
        page: parse_positive_int(params["page"], 1),
        limit: parse_positive_int(params["limit"], Visitors.default_limit())
      )

    json(conn, result)
  end

  # GET /api/stats/:domain/plus-sessions/:session_id
  def journey(conn, %{"session_id" => session_id}) do
    site = conn.assigns.site

    with {:ok, id} <- Visitors.parse_session_id(session_id),
         %{} = journey <- Visitors.journey(site, id, site.timezone) do
      json(conn, journey)
    else
      _ -> conn |> put_status(404) |> json(%{error: "Session not found"})
    end
  end

  defp parse_positive_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} when int > 0 -> int
      _ -> default
    end
  end

  defp parse_positive_int(_, default), do: default
end
