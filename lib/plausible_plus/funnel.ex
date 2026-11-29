defmodule PlausiblePlus.Funnel do
  @moduledoc """
  Plausible Plus: a saved funnel.

  Steps are stored as JSON, each one of:
    * `%{"goal_id" => 12}` (an existing goal of the site)
    * `%{"type" => "page", "path" => "/pricing"}` (wildcards * and ** like goals)
    * `%{"type" => "event", "name" => "Signup"}`

  `scope`: "session" (all steps within one visit) or "visitor" (across visits in the period).
  `mode`: "sequential" (other activity between steps allowed) or "strict" (steps directly in a row).
  """
  use Ecto.Schema
  import Ecto.Changeset

  @schema_prefix "plausible_plus"
  @min_steps 2
  @max_steps 8

  schema "funnels" do
    field :site_id, :integer
    field :name, :string
    field :scope, :string, default: "session"
    field :mode, :string, default: "sequential"
    field :steps, PlausiblePlus.JSONList, default: []
    timestamps(type: :naive_datetime)
  end

  def min_steps, do: @min_steps
  def max_steps, do: @max_steps

  def changeset(funnel, attrs) do
    funnel
    |> cast(attrs, [:site_id, :name, :scope, :mode, :steps])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:site_id, :name, :steps])
    |> validate_length(:name, min: 1, max: 120)
    |> validate_inclusion(:scope, ["session", "visitor"])
    |> validate_inclusion(:mode, ["sequential", "strict"])
    |> validate_steps()
    |> unique_constraint(:name,
      name: :funnels_site_id_name_key,
      message: "a funnel with this name already exists"
    )
  end

  defp validate_steps(changeset) do
    validate_change(changeset, :steps, fn :steps, steps ->
      cond do
        length(steps) < @min_steps or length(steps) > @max_steps ->
          [steps: "a funnel needs between #{@min_steps} and #{@max_steps} steps"]

        not Enum.all?(steps, &valid_step?/1) ->
          [steps: "every step needs a goal, a page path or an event name"]

        true ->
          []
      end
    end)
  end

  defp valid_step?(%{"goal_id" => id}) when is_integer(id), do: true
  defp valid_step?(%{"type" => "page", "path" => p}) when is_binary(p) and p != "", do: true
  defp valid_step?(%{"type" => "event", "name" => n}) when is_binary(n) and n != "", do: true
  defp valid_step?(_), do: false
end
