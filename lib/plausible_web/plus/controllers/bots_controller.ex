defmodule PlausibleWeb.Plus.BotsController do
  @moduledoc "Plausible Plus: switch for hiding obvious bots, used by the dashboard."
  use PlausibleWeb, :controller

  alias Plausible.Stats.Query
  alias PlausiblePlus.Bots

  @editors [:owner, :admin, :editor, :super_admin]
  @admins [:owner, :admin, :super_admin]

  plug(PlausibleWeb.Plugs.AuthorizeSiteAccess, [:owner, :admin, :editor, :viewer, :super_admin])

  # GET /api/stats/:domain/plus-bots (+ the usual dashboard filter and period params)
  def show(conn, params) do
    site = conn.assigns.site
    query = Query.from(site, params)

    json(
      conn,
      Map.merge(Bots.count(query), %{
        enabled: Bots.enabled?(site),
        can_edit: conn.assigns.site_role in @editors,
        can_edit_all: conn.assigns.site_role in @admins,
        imported: query.imports_in_range != []
      })
    )
  end

  # PUT /api/stats/:domain/plus-bots {"enabled": true, "all_sites": false}
  def update(conn, params) do
    site = conn.assigns.site
    all? = params["all_sites"] == true

    if conn.assigns.site_role in if(all?, do: @admins, else: @editors) do
      ids = if all?, do: team_site_ids(site), else: [site.id]
      if params["enabled"] == true, do: Bots.enable(ids), else: Bots.disable(ids)
      json(conn, %{ok: true})
    else
      conn |> put_status(403) |> json(%{error: "Only editors can change this"})
    end
  end

  defp team_site_ids(site) do
    import Ecto.Query

    Plausible.Repo.all(
      from(s in Plausible.Site.regular(), where: s.team_id == ^site.team_id, select: s.id)
    )
  end
end
