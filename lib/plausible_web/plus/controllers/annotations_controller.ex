defmodule PlausibleWeb.Plus.AnnotationsController do
  @moduledoc """
  Plausible Plus: internal API for annotations in the dashboard graph.
  Everyone who can see the dashboard can read them; editors and up can
  add, change and remove them.
  """
  use PlausibleWeb, :controller

  alias PlausiblePlus.Annotations

  @editors [:owner, :admin, :editor, :super_admin]

  def index(conn, params) do
    site = conn.assigns.site
    from = parse(params["from"], ~D[1970-01-01])
    to = parse(params["to"], ~D[2999-12-31])

    json(conn, %{
      annotations: Annotations.list(site, from, to),
      can_edit: conn.assigns[:site_role] in @editors
    })
  end

  def create(conn, params) do
    with :ok <- can_edit(conn),
         {:ok, id} <-
           Annotations.create(
             conn.assigns.site,
             conn.assigns[:current_user],
             params["date"],
             params["text"]
           ) do
      json(conn, %{id: id})
    else
      error -> error_response(conn, error)
    end
  end

  def update(conn, %{"id" => id} = params) do
    with :ok <- can_edit(conn),
         :ok <- Annotations.update(conn.assigns.site, to_id(id), params["date"], params["text"]) do
      json(conn, %{ok: true})
    else
      error -> error_response(conn, error)
    end
  end

  def delete(conn, %{"id" => id}) do
    with :ok <- can_edit(conn),
         :ok <- Annotations.delete(conn.assigns.site, to_id(id)) do
      json(conn, %{ok: true})
    else
      error -> error_response(conn, error)
    end
  end

  defp can_edit(conn) do
    if conn.assigns[:site_role] in @editors,
      do: :ok,
      else: {:error, :forbidden}
  end

  defp error_response(conn, {:error, :forbidden}),
    do: conn |> put_status(403) |> json(%{error: "Only editors can change annotations"})

  defp error_response(conn, {:error, message}) when is_binary(message),
    do: conn |> put_status(400) |> json(%{error: message})

  defp to_id(id) when is_integer(id), do: id

  defp to_id(id) do
    case Integer.parse(to_string(id)) do
      {int, ""} -> int
      _ -> 0
    end
  end

  defp parse(nil, default), do: default

  defp parse(value, default) do
    case Date.from_iso8601(String.slice(value, 0, 10)) do
      {:ok, date} -> date
      _ -> default
    end
  end
end
