defmodule PlausibleWeb.Plus.AlertsController do
  @moduledoc """
  Plausible Plus: "Alerts" page in the team settings (see
  `PlausibleWeb.Plus.Live.Alerts`).
  """
  use PlausibleWeb, :controller
  use Phoenix.Component

  plug(Plausible.Plugs.AuthorizeTeamAccess, [:owner, :admin])

  def index(conn, _params) do
    team = conn.assigns.current_team

    conn
    |> put_view(__MODULE__)
    |> render("index.html",
      team_id: team.id,
      layout: {PlausibleWeb.LayoutView, :settings},
      connect_live_socket: true
    )
  end

  def render("index.html", assigns) do
    ~H"""
    <PlausibleWeb.Components.Generic.settings_tiles>
      {live_render(@conn, PlausibleWeb.Plus.Live.Alerts,
        id: "alerts-live",
        session: %{"team_id" => @team_id}
      )}
    </PlausibleWeb.Components.Generic.settings_tiles>
    """
  end
end
