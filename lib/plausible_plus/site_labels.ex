defmodule PlausiblePlus.SiteLabels do
  @moduledoc """
  Plausible Plus: labels to group a team's sites (e.g. "FeatherFlow",
  "Directories", "Tools") and filter the sites page by them. A site can
  have any number of labels. The selected label is remembered per user.
  """

  alias Plausible.Repo

  @doc "Labels of a team with their site ids, sorted by name."
  def list(%{id: team_id}) do
    {:ok, %{rows: rows}} =
      Repo.query(
        """
        SELECT l.id, l.name, COALESCE(array_agg(ls.site_id) FILTER (WHERE ls.site_id IS NOT NULL), '{}')
        FROM plausible_plus.site_labels l
        LEFT JOIN plausible_plus.site_label_sites ls ON ls.label_id = l.id
        WHERE l.team_id = $1
        GROUP BY l.id, l.name
        ORDER BY lower(l.name)
        """,
        [team_id]
      )

    Enum.map(rows, fn [id, name, site_ids] -> %{id: id, name: name, site_ids: site_ids} end)
  rescue
    _ -> []
  end

  def list(_), do: []

  def create(%{id: team_id}, name) do
    name = String.trim(name || "")

    cond do
      name == "" ->
        {:error, "Please enter a name."}

      String.length(name) > 40 ->
        {:error, "Please use at most 40 characters."}

      true ->
        case Repo.query(
               "INSERT INTO plausible_plus.site_labels (team_id, name) VALUES ($1, $2) RETURNING id",
               [team_id, name]
             ) do
          {:ok, %{rows: [[id]]}} -> {:ok, id}
          {:error, _} -> {:error, "A label called \"#{name}\" already exists."}
        end
    end
  end

  def rename(team, label_id, name) do
    name = String.trim(name || "")

    if name == "" or String.length(name) > 40 do
      {:error, "Please enter a name with at most 40 characters."}
    else
      case Repo.query(
             "UPDATE plausible_plus.site_labels SET name = $3 WHERE id = $1 AND team_id = $2",
             [label_id, team.id, name]
           ) do
        {:ok, _} -> :ok
        {:error, _} -> {:error, "A label called \"#{name}\" already exists."}
      end
    end
  end

  def delete(team, label_id) do
    Repo.query("DELETE FROM plausible_plus.site_labels WHERE id = $1 AND team_id = $2", [
      label_id,
      team.id
    ])

    :ok
  end

  @doc "Adds or removes one site from one label (both must belong to the team)."
  def toggle(team, label_id, site_id, on?) do
    if belongs?(team, label_id, site_id) do
      if on? do
        Repo.query(
          "INSERT INTO plausible_plus.site_label_sites (label_id, site_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
          [label_id, site_id]
        )
      else
        Repo.query(
          "DELETE FROM plausible_plus.site_label_sites WHERE label_id = $1 AND site_id = $2",
          [label_id, site_id]
        )
      end

      :ok
    else
      {:error, "Not part of this team."}
    end
  end

  defp belongs?(team, label_id, site_id) do
    match?(
      {:ok, %{rows: [[true]]}},
      Repo.query(
        """
        SELECT EXISTS (SELECT 1 FROM plausible_plus.site_labels WHERE id = $1 AND team_id = $3)
           AND EXISTS (SELECT 1 FROM public.sites WHERE id = $2 AND team_id = $3)
        """,
        [label_id, site_id, team.id]
      )
    )
  end

  # ---------- remembered selection ----------

  def selected(%{id: user_id}, team) do
    with {:ok, %{rows: [[id]]}} when is_integer(id) <-
           Repo.query("SELECT sites_label FROM plausible_plus.user_settings WHERE user_id = $1", [
             user_id
           ]),
         %{} = label <- Enum.find(list(team), &(&1.id == id)) do
      label
    else
      _ -> nil
    end
  rescue
    _ -> nil
  end

  def selected(_, _), do: nil

  def select(%{id: user_id}, label_id) do
    Repo.query(
      """
      INSERT INTO plausible_plus.user_settings (user_id, sites_label, updated_at)
      VALUES ($1, $2, now())
      ON CONFLICT (user_id) DO UPDATE SET sites_label = EXCLUDED.sites_label, updated_at = now()
      """,
      [user_id, label_id]
    )

    :ok
  rescue
    _ -> :ok
  end
end
