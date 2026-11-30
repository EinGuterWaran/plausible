defmodule PlausiblePlus.Annotations do
  @moduledoc """
  Plausible Plus: annotations, short notes on a date that show up as markers
  in the dashboard graph (e.g. "Launched on Product Hunt", "Newsletter sent").

  A note on a site also shows in the "All sites" dashboard of its team, and a
  note made in "All sites" belongs to the team's consolidated view.
  """

  alias Plausible.Repo

  @max_length 280

  def max_length, do: @max_length

  @doc "Notes between two dates (inclusive), oldest first."
  def list(site, from \\ ~D[1970-01-01], to \\ ~D[2999-12-31]) do
    ids = site_ids(site)

    {:ok, %{rows: rows}} =
      Repo.query(
        """
        SELECT a.id, a.date, a.text, a.site_id, s.domain, u.name
        FROM plausible_plus.annotations a
        JOIN public.sites s ON s.id = a.site_id
        LEFT JOIN public.users u ON u.id = a.user_id
        WHERE a.site_id = ANY($1) AND a.date >= $2 AND a.date <= $3
        ORDER BY a.date, a.id
        """,
        [ids, from, to]
      )

    Enum.map(rows, fn [id, date, text, site_id, domain, author] ->
      %{
        id: id,
        date: Date.to_iso8601(date),
        text: text,
        author: author,
        site: if(site_id == site.id, do: nil, else: domain)
      }
    end)
  end

  # the consolidated view also shows the notes of its sites
  defp site_ids(%{consolidated: true} = site) do
    [site.id | PlausiblePlus.ConsolidatedView.site_ids(site)]
  end

  defp site_ids(site), do: [site.id]

  def create(site, user, date, text) do
    with {:ok, date} <- parse_date(date),
         {:ok, text} <- validate_text(text) do
      {:ok, %{rows: [[id]]}} =
        Repo.query(
          """
          INSERT INTO plausible_plus.annotations (site_id, date, text, user_id)
          VALUES ($1, $2, $3, $4) RETURNING id
          """,
          [site.id, date, text, user && user.id]
        )

      {:ok, id}
    end
  end

  def update(site, id, date, text) do
    with {:ok, date} <- parse_date(date),
         {:ok, text} <- validate_text(text),
         {:ok, %{num_rows: 1}} <-
           Repo.query(
             """
             UPDATE plausible_plus.annotations SET date = $3, text = $4, updated_at = now()
             WHERE id = $1 AND site_id = ANY($2)
             """,
             [id, site_ids(site), date, text]
           ) do
      :ok
    else
      {:ok, _} -> {:error, "Annotation not found"}
      error -> error
    end
  end

  def delete(site, id) do
    case Repo.query(
           "DELETE FROM plausible_plus.annotations WHERE id = $1 AND site_id = ANY($2)",
           [id, site_ids(site)]
         ) do
      {:ok, %{num_rows: 1}} -> :ok
      _ -> {:error, "Annotation not found"}
    end
  end

  defp parse_date(%Date{} = date), do: {:ok, date}

  defp parse_date(date) when is_binary(date) do
    case Date.from_iso8601(String.slice(date, 0, 10)) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, "Please pick a valid date"}
    end
  end

  defp parse_date(_), do: {:error, "Please pick a date"}

  defp validate_text(text) when is_binary(text) do
    text = String.trim(text)

    cond do
      text == "" ->
        {:error, "Please write a short note"}

      String.length(text) > @max_length ->
        {:error, "Please keep it under #{@max_length} characters"}

      true ->
        {:ok, text}
    end
  end

  defp validate_text(_), do: {:error, "Please write a short note"}
end
