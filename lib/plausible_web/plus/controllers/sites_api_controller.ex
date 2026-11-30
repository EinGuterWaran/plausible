defmodule PlausibleWeb.Plus.SitesApiController do
  @moduledoc """
  Plausible Plus: Sites API for the Community Edition.

  Same paths and payloads as Plausible's Sites API, built on Plausible's own
  functions (Sites.create, Goals.find_or_create, Props.allow, Site.Removal, ...).
  Authentication: any Plausible API key ("Authorization: Bearer <key>").
  Write access needs the role owner or admin (editor for goals and custom properties).
  """
  use PlausibleWeb, :controller
  use Plausible.Repo

  alias Plausible.{Goals, Props, Sites}

  # ---------- Sites ----------

  def index(conn, params) do
    user = conn.assigns.current_user
    page = Sites.list(user, %{"page_size" => min(to_int(params["limit"], 100), 1000)})

    sites =
      page.entries
      |> filter_team(params["team_id"])
      |> Enum.map(&site_json/1)

    json(conn, %{sites: sites, meta: %{total: length(sites)}})
  end

  def teams_index(conn, _params) do
    teams =
      conn.assigns.current_user
      |> Plausible.Teams.Users.teams()
      |> Enum.map(&%{id: &1.identifier, name: Plausible.Teams.name(&1)})

    json(conn, %{teams: teams})
  end

  def get_site(conn, %{"site_id" => site_id}) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor, :viewer]) do
      json(conn, Map.put(site_json(site), :custom_properties, site.allowed_event_props || []))
    end
  end

  def create_site(conn, params) do
    user = conn.assigns.current_user

    with {:ok, team} <- resolve_team(conn, params["team_id"]),
         {:ok, %{site: site}} <-
           Sites.create(
             user,
             %{"domain" => params["domain"], "timezone" => params["timezone"] || "Etc/UTC"},
             team
           ) do
      json(conn, site_json(site))
    else
      {:error, :site, %Ecto.Changeset{} = changeset, _} ->
        error(conn, 400, changeset_error(changeset))

      {:error, _, :permission_denied, _} ->
        error(conn, 403, "You can't add sites to the selected team.")

      {:error, _, {:over_limit, limit}, _} ->
        error(conn, 403, "Your account has reached the limit of #{limit} sites.")

      {:error, message} when is_binary(message) ->
        error(conn, 400, message)

      _ ->
        error(conn, 400, "Could not create the site.")
    end
  end

  def update_site(conn, %{"site_id" => site_id} = params) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin]),
         {:domain, domain} when is_binary(domain) <- {:domain, params["domain"]},
         {:ok, site} <- Plausible.Site.Domain.change(site, domain) do
      json(conn, site_json(site))
    else
      {:domain, _} -> error(conn, 400, "domain is required")
      {:error, %Ecto.Changeset{} = changeset} -> error(conn, 400, changeset_error(changeset))
      other -> other
    end
  end

  def delete_site(conn, %{"site_id" => site_id}) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin]) do
      Plausible.Site.Removal.run(site)
      json(conn, %{deleted: true})
    end
  end

  # ---------- Goals ----------

  def goals_index(conn, %{"site_id" => site_id}) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor, :viewer]) do
      json(conn, %{goals: site |> Goals.for_site() |> Enum.map(&goal_json/1)})
    end
  end

  def find_or_create_goal(conn, %{"site_id" => site_id} = params) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor]) do
      case Goals.find_or_create(site, params) do
        {:ok, goal} -> json(conn, goal_json(goal))
        {:missing, field} -> error(conn, 400, "Parameter `#{field}` is required to create a goal")
        {:error, %Ecto.Changeset{} = changeset} -> error(conn, 400, changeset_error(changeset))
        _ -> error(conn, 400, "goal_type must be \"event\" or \"page\"")
      end
    end
  end

  def delete_goal(conn, %{"site_id" => site_id, "goal_id" => goal_id}) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor]),
         {id, ""} <- Integer.parse(goal_id),
         :ok <- Goals.delete(id, site) do
      json(conn, %{deleted: true})
    else
      %Plug.Conn{} = conn -> conn
      _ -> error(conn, 404, "Goal could not be found")
    end
  end

  # ---------- Shared links ----------

  def find_or_create_shared_link(conn, %{"site_id" => site_id} = params) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor]),
         name when is_binary(name) and name != "" <- params["name"] do
      link =
        Repo.get_by(Plausible.Site.SharedLink, site_id: site.id, name: name) ||
          case Sites.create_shared_link(site, name, skip_feature_check?: true) do
            {:ok, link} -> link
            _ -> nil
          end

      if link,
        do: json(conn, %{name: link.name, url: Sites.shared_link_url(site, link)}),
        else: error(conn, 400, "Could not create the shared link")
    else
      %Plug.Conn{} = conn -> conn
      _ -> error(conn, 400, "Parameter `name` is required to create a shared link")
    end
  end

  # ---------- Custom properties ----------

  def custom_props_index(conn, %{"site_id" => site_id}) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor, :viewer]) do
      json(conn, %{custom_properties: Enum.map(site.allowed_event_props || [], &%{property: &1})})
    end
  end

  def add_custom_prop(conn, %{"site_id" => site_id} = params) do
    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor]),
         prop when is_binary(prop) and prop != "" <- params["property"],
         {:ok, _} <- Props.allow(site, prop) do
      json(conn, %{created: true})
    else
      %Plug.Conn{} = conn -> conn
      {:error, %Ecto.Changeset{} = changeset} -> error(conn, 400, changeset_error(changeset))
      _ -> error(conn, 400, "Parameter `property` is required")
    end
  end

  def delete_custom_prop(conn, %{"site_id" => site_id, "property" => property}) do
    prop = property |> List.wrap() |> Enum.join("/")

    with {:ok, site} <- get_site(conn, site_id, [:owner, :admin, :editor]),
         {:ok, _} <- Props.disallow(site, prop) do
      json(conn, %{deleted: true})
    else
      %Plug.Conn{} = conn -> conn
      _ -> error(conn, 400, "Could not remove the property")
    end
  end

  # ---------- Helpers ----------

  defp get_site(conn, site_id, roles) do
    case Sites.get_for_user(conn.assigns.current_user, site_id || "",
           roles: roles ++ [:super_admin]
         ) do
      %Plausible.Site{} = site -> {:ok, Repo.preload(site, :team)}
      nil -> error(conn, 404, "Site could not be found")
    end
  end

  defp resolve_team(conn, nil), do: {:ok, conn.assigns[:current_team]}

  defp resolve_team(conn, identifier) do
    team =
      conn.assigns.current_user
      |> Plausible.Teams.Users.teams()
      |> Enum.find(&(&1.identifier == identifier))

    if team, do: {:ok, team}, else: {:error, "Team #{identifier} not found"}
  end

  defp filter_team(sites, nil), do: sites

  defp filter_team(sites, identifier) do
    Enum.filter(sites, fn site -> Repo.preload(site, :team).team.identifier == identifier end)
  end

  defp site_json(site), do: %{domain: site.domain, timezone: site.timezone}

  defp goal_json(goal) do
    %{
      id: goal.id,
      display_name: goal.display_name,
      goal_type: if(goal.page_path, do: "page", else: "event"),
      event_name: goal.event_name,
      page_path: goal.page_path
    }
  end

  defp error(conn, status, message) do
    conn |> put_status(status) |> json(%{error: message}) |> halt()
  end

  defp changeset_error(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {k, v}, acc -> String.replace(acc, "%{#{k}}", to_string(v)) end)
    end)
    |> Enum.map_join(", ", fn {field, msgs} ->
      "#{field}: #{msgs |> Enum.join(", ") |> String.trim()}"
    end)
  end

  defp to_int(nil, default), do: default

  defp to_int(value, default) do
    case Integer.parse(to_string(value)) do
      {n, _} -> n
      :error -> default
    end
  end
end
