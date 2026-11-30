defmodule PlausiblePlus.Teams do
  @moduledoc """
  Plausible Plus: create a new, empty team at any time.

  Plausible 3.2 only offers "Create a team" from "My personal sites" and
  turns that into the team. Newer Plausible versions can also create an
  empty team from anywhere; this is the same for the Community Edition.
  The new team is set up right away and the current user is its owner.
  """

  alias Plausible.{Repo, Teams}

  def create(user, name) do
    name = String.trim(name || "")

    changeset =
      %Teams.Team{}
      |> Teams.Team.changeset(%{name: name})
      |> Ecto.Changeset.validate_length(:name, max: 255)
      |> Ecto.Changeset.validate_exclusion(:name, [Teams.default_name()],
        message: "please choose a different name"
      )

    if changeset.valid? do
      Repo.transaction(fn ->
        team =
          changeset
          |> Repo.insert!()
          |> Teams.Team.setup_changeset()
          |> Repo.update!()

        team
        |> Teams.Membership.changeset(user, :owner)
        |> Repo.insert!()

        team
      end)
    else
      {:error, changeset}
    end
  end
end
