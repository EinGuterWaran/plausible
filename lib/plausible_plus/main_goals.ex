defmodule PlausiblePlus.MainGoals do
  @moduledoc """
  Plausible Plus: which goals count for the conversion rate of a site in "What you shipped".

  Many goals only say that something was seen or opened. Editors mark the ones that matter with
  a star in Site settings → Goals. Without a star all custom events count, except 404 pages.
  """

  alias Plausible.{Goal, Goals, Repo, Site}

  @doc "The ones of the given goal ids that have a star."
  def ids(goal_ids) do
    %{rows: rows} =
      Repo.query!("SELECT goal_id FROM plausible_plus.main_goals WHERE goal_id = ANY($1)", [
        goal_ids
      ])

    List.flatten(rows)
  end

  @doc "Goals that count for the conversion rate."
  def for_site(%Site{} = site) do
    goals = Goals.for_site(site)
    main = goals |> Enum.map(& &1.id) |> ids()

    case Enum.filter(goals, &(&1.id in main)) do
      [] -> Enum.filter(goals, &(is_binary(&1.event_name) and &1.event_name != "404"))
      chosen -> chosen
    end
  end

  def toggle(%Goal{id: id}) do
    if ids([id]) == [], do: add([id]), else: remove([id])
  end

  @doc "Exactly these goals get a star, by display name. An empty list goes back to the default."
  def set(%Site{} = site, names) when is_list(names) do
    goals = Goals.for_site(site)
    known = Map.new(goals, &{Goal.display_name(&1), &1.id})

    case Enum.reject(names, &Map.has_key?(known, &1)) do
      [] ->
        {:ok, _} =
          Repo.transaction(fn ->
            remove(Enum.map(goals, & &1.id))
            add(Enum.map(names, &known[&1]))
          end)

        :ok

      unknown ->
        {:error, "Unknown goals: #{Enum.map_join(unknown, ", ", &to_string/1)}"}
    end
  end

  defp add(ids) do
    Repo.query!(
      "INSERT INTO plausible_plus.main_goals SELECT unnest($1::bigint[]) ON CONFLICT DO NOTHING",
      [ids]
    )
  end

  defp remove(ids),
    do: Repo.query!("DELETE FROM plausible_plus.main_goals WHERE goal_id = ANY($1)", [ids])
end
