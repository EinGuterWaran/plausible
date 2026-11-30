defmodule PlausibleWeb.Plus.FunnelController do
  @moduledoc """
  Plausible Plus: funnel settings page and the dashboard's funnel data endpoint (Community Edition).
  """
  use PlausibleWeb, :controller
  use Phoenix.Component

  alias Plausible.Stats.Query
  alias PlausiblePlus.Funnels

  # Same access rules as Plausible's own site settings pages
  plug(PlausibleWeb.RequireAccountPlug when action == :settings)

  plug(
    PlausibleWeb.Plugs.AuthorizeSiteAccess,
    [:owner, :admin, :editor, :super_admin] when action == :settings
  )

  # GET /:domain/settings/funnels (inside the site settings layout)
  def settings(conn, _params) do
    conn
    |> put_view(__MODULE__)
    |> render("settings_funnels.html",
      dogfood_page_path: "/:dashboard/settings/funnels",
      connect_live_socket: true,
      layout: {PlausibleWeb.LayoutView, "site_settings.html"}
    )
  end

  def render("settings_funnels.html", assigns) do
    ~H"""
    <PlausibleWeb.Components.Generic.settings_tiles>
      <div>
        {live_render(@conn, PlausibleWeb.Plus.Live.FunnelSettings,
          id: "funnel-settings",
          session: %{"site_id" => @site.id, "domain" => @site.domain}
        )}
      </div>
    </PlausibleWeb.Components.Generic.settings_tiles>
    """
  end

  # GET /api/stats/:domain/plus-revenue (used by the dashboard's Revenue tab)
  def revenue(conn, params) do
    site = conn.assigns.site
    query = Query.from(site, params)
    %{first: first, last: last} = query.utc_time_range

    breakdown =
      if params["breakdown"] in PlausiblePlus.Revenue.breakdowns(),
        do: params["breakdown"],
        else: "goal"

    json(conn, PlausiblePlus.Revenue.report(site, first, last, breakdown))
  end

  # GET /api/stats/:domain/funnels/:id (used by the dashboard's Funnels tab)
  def stats(conn, %{"id" => id} = params) do
    site = conn.assigns.site

    with {funnel_id, ""} <- Integer.parse(id),
         %PlausiblePlus.Funnel{} = funnel <- Funnels.get(site, funnel_id) do
      query = Query.from(site, params)
      %{first: first, last: last} = query.utc_time_range
      result = Funnels.run(site, funnel, first, last)
      json(conn, Map.put(result, :filters_ignored, query.filters != []))
    else
      _ -> conn |> put_status(404) |> json(%{error: "Funnel not found"})
    end
  end
end
