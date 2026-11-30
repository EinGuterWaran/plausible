defmodule PlausibleWeb.Plus.SiteAccessController do
  @moduledoc """
  Plausible Plus: "Site access" page in the team settings (see
  `PlausibleWeb.Plus.Live.SiteAccess`).
  """
  use PlausibleWeb, :controller
  use Phoenix.Component

  plug(Plausible.Plugs.AuthorizeTeamAccess, [:owner, :admin])

  def index(conn, _params) do
    team = conn.assigns.current_team

    if Plausible.Teams.setup?(team) do
      conn
      |> put_view(__MODULE__)
      |> render("index.html",
        team_id: team.id,
        layout: {PlausibleWeb.LayoutView, :settings},
        connect_live_socket: true
      )
    else
      redirect(conn, to: "/sites")
    end
  end

  def render("index.html", assigns) do
    ~H"""
    <PlausibleWeb.Components.Generic.settings_tiles>
      {live_render(@conn, PlausibleWeb.Plus.Live.SiteAccess,
        id: "site-access-live",
        session: %{"team_id" => @team_id}
      )}
    </PlausibleWeb.Components.Generic.settings_tiles>
    """
  end
end
