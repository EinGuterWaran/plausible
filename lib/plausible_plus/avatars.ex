defmodule PlausiblePlus.Avatars do
  @moduledoc """
  Plausible Plus: uploaded profile pictures.

  Plausible shows profile pictures from Gravatar through its own proxy at
  `/avatar/:hash` (hash = md5 of the e-mail address). An uploaded picture
  is looked up by the same hash first, so every place in Plausible that
  shows a profile picture picks it up without further changes. Without an
  upload, Gravatar is used as before.
  """

  alias Plausible.Repo

  @max_bytes 2_000_000
  @types %{
    "image/png" => "PNG",
    "image/jpeg" => "JPEG",
    "image/webp" => "WebP",
    "image/gif" => "GIF"
  }

  def max_bytes, do: @max_bytes

  @doc "Uploaded picture for an `/avatar/:hash` request, or nil."
  def get_by_hash(hash) when is_binary(hash) do
    case Repo.query(
           """
           SELECT a.content_type, a.data FROM plausible_plus.avatars a
           JOIN public.users u ON u.id = a.user_id
           WHERE md5(lower(trim(u.email))) = $1
           LIMIT 1
           """,
           [String.downcase(hash)]
         ) do
      {:ok, %{rows: [[type, data]]}} -> {type, data}
      _ -> nil
    end
  rescue
    _ -> nil
  end

  def get_by_hash(_), do: nil

  def uploaded?(%{id: user_id}) do
    match?(
      {:ok, %{rows: [_]}},
      Repo.query("SELECT 1 FROM plausible_plus.avatars WHERE user_id = $1", [user_id])
    )
  rescue
    _ -> false
  end

  def put(%{id: user_id}, %Plug.Upload{path: path}) do
    with {:ok, %File.Stat{size: size}} <- File.stat(path),
         :ok <-
           if(size <= @max_bytes, do: :ok, else: {:error, "The picture can be at most 2 MB."}),
         {:ok, data} <- File.read(path),
         {:ok, type} <- detect(data) do
      Repo.query!(
        """
        INSERT INTO plausible_plus.avatars (user_id, content_type, data, updated_at)
        VALUES ($1, $2, $3, now())
        ON CONFLICT (user_id) DO UPDATE
          SET content_type = EXCLUDED.content_type, data = EXCLUDED.data, updated_at = now()
        """,
        [user_id, type, data]
      )

      :ok
    else
      {:error, message} when is_binary(message) -> {:error, message}
      _ -> {:error, "The picture could not be read."}
    end
  end

  def put(_user, _), do: {:error, "Please choose a picture."}

  def delete(%{id: user_id}) do
    Repo.query("DELETE FROM plausible_plus.avatars WHERE user_id = $1", [user_id])
    :ok
  end

  # The file type is taken from the file's content, not its name.
  defp detect(<<0x89, "PNG", _::binary>>), do: {:ok, "image/png"}
  defp detect(<<0xFF, 0xD8, 0xFF, _::binary>>), do: {:ok, "image/jpeg"}
  defp detect(<<"RIFF", _::binary-size(4), "WEBP", _::binary>>), do: {:ok, "image/webp"}
  defp detect(<<"GIF8", _::binary>>), do: {:ok, "image/gif"}

  defp detect(_),
    do: {:error, "Please upload a #{@types |> Map.values() |> Enum.join(", ")} picture."}
end
