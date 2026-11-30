defmodule PlausibleWeb.Plus.TeamController do
  @moduledoc """
  Plausible Plus: page to create a new, empty team (see `PlausiblePlus.Teams`).
  """
  use PlausibleWeb, :controller
  use Phoenix.Component

  import PlausibleWeb.Components.Generic
  import PlausibleWeb.Live.Components.Form

  def new(conn, _params) do
    form = %Plausible.Teams.Team{} |> Ecto.Changeset.change() |> to_form(as: :team)
    render_new(conn, form)
  end

  def create(conn, %{"team" => %{"name" => name}}) do
    case PlausiblePlus.Teams.create(conn.assigns.current_user, name) do
      {:ok, team} ->
        conn
        |> put_flash(:success, "Your team \"#{team.name}\" is now created")
        |> redirect(to: Routes.site_path(conn, :index, __team: team.identifier))

      {:error, %Ecto.Changeset{} = changeset} ->
        render_new(conn, to_form(%{changeset | action: :insert}, as: :team))
    end
  end

  def create(conn, _params), do: redirect(conn, to: "/plus/teams/new")

  defp render_new(conn, form) do
    conn
    |> put_view(__MODULE__)
    |> render("new.html", form: form)
  end

  def render("new.html", assigns) do
    ~H"""
    <.focus_box>
      <:title>Create a team</:title>
      <:subtitle>
        A new, empty team. You will be its owner and can add sites and invite members afterwards.
      </:subtitle>

      <.form :let={f} for={@form} action="/plus/teams" method="post">
        <.input field={f[:name]} label="Team name" autofocus autocomplete="off" mt?={false} />
        <.button type="submit" class="w-full">
          Create team
        </.button>
      </.form>
    </.focus_box>
    """
  end
end
