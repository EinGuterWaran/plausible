defmodule PlausibleWeb.Plus.AvatarController do
  @moduledoc """
  Plausible Plus: upload and remove the profile picture (Account settings ->
  Preferences), see `PlausiblePlus.Avatars`.
  """
  use PlausibleWeb, :controller

  alias PlausiblePlus.Avatars

  @back "/settings/preferences#update-avatar"

  def upload(conn, %{"avatar" => %{"file" => %Plug.Upload{} = upload}}) do
    case Avatars.put(conn.assigns.current_user, upload) do
      :ok ->
        conn
        |> put_flash(:success, "Your profile picture is updated")
        |> redirect(to: @back)

      {:error, message} ->
        conn
        |> put_flash(:error, message)
        |> redirect(to: @back)
    end
  end

  def upload(conn, _params) do
    conn
    |> put_flash(:error, "Please choose a picture.")
    |> redirect(to: @back)
  end

  def delete(conn, _params) do
    :ok = Avatars.delete(conn.assigns.current_user)

    conn
    |> put_flash(:success, "Your uploaded profile picture is removed")
    |> redirect(to: @back)
  end
end
