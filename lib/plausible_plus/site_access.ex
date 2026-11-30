defmodule PlausiblePlus.SiteAccess do
  @moduledoc """
  Plausible Plus: who can see which site of a team, as one matrix.

  It uses Plausible's own access model, nothing new is stored:

    * Team members (owner, admin, editor, viewer, billing) see every site.
    * Guests only see the sites they have a guest membership for, as
      viewer or editor.
    * Pending guest invitations are shown as their own column.

  Changing a cell adds, changes or removes a guest membership. For people
  who are not in the team yet, Plausible's normal invitation is sent.
  """

  import Ecto.Query

  alias Plausible.{Repo, Site, Teams}
  alias Plausible.Teams.{GuestInvitation, GuestMembership, Membership}

  @roles [:viewer, :editor]

  def roles, do: @roles

  @doc "Everything the matrix shows for a team."
  def load(%Teams.Team{} = team) do
    sites =
      Repo.all(from(s in Site.regular(), where: s.team_id == ^team.id, order_by: [asc: s.domain]))

    memberships =
      Repo.all(
        from(tm in Membership,
          where: tm.team_id == ^team.id,
          preload: [:user, guest_memberships: :site]
        )
      )

    {guests, members} = Enum.split_with(memberships, &(&1.role == :guest))

    invitations =
      Repo.all(
        from(gi in GuestInvitation,
          join: ti in assoc(gi, :team_invitation),
          where: ti.team_id == ^team.id,
          preload: [team_invitation: ti]
        )
      )
      |> Enum.group_by(&String.downcase(&1.team_invitation.email))

    people =
      Enum.map(sort_people(members), &member_column/1) ++
        Enum.map(sort_people(guests), &guest_column/1) ++
        Enum.map(Enum.sort_by(invitations, &elem(&1, 0)), &invitation_column/1)

    %{sites: sites, people: people}
  end

  defp sort_people(memberships) do
    Enum.sort_by(memberships, fn tm ->
      {role_rank(tm.role), String.downcase(tm.user.name || tm.user.email)}
    end)
  end

  defp role_rank(role),
    do: Enum.find_index([:owner, :admin, :billing, :editor, :viewer, :guest], &(&1 == role)) || 9

  defp member_column(tm) do
    %{
      id: "m-#{tm.id}",
      kind: :member,
      membership_id: tm.id,
      user: tm.user,
      name: tm.user.name,
      email: tm.user.email,
      role: tm.role,
      access: %{}
    }
  end

  defp guest_column(tm) do
    %{
      id: "g-#{tm.id}",
      kind: :guest,
      membership_id: tm.id,
      user: tm.user,
      name: tm.user.name,
      email: tm.user.email,
      role: :guest,
      access: Map.new(tm.guest_memberships, &{&1.site_id, &1.role})
    }
  end

  defp invitation_column({email, guest_invitations}) do
    %{
      id: "i-" <> Base.url_encode64(email, padding: false),
      kind: :invitation,
      email: email,
      name: nil,
      user: nil,
      role: :invited,
      access: Map.new(guest_invitations, &{&1.site_id, &1.role}),
      invitations: Map.new(guest_invitations, &{&1.site_id, &1})
    }
  end

  # ---------- changes ----------

  @doc """
  Sets the access of one person to one site. `role` is :viewer, :editor or
  :none. Works for guests and pending invitations.
  """
  def set(team, inviter, person_id, site_id, role) do
    with {:ok, site} <- fetch_site(team, site_id) do
      case parse_person(person_id) do
        {:guest, membership_id} -> set_guest(team, membership_id, site, role)
        {:invitation, email} -> set_invitation(team, inviter, email, site, role)
        _ -> {:error, "Team members already see every site."}
      end
    end
  end

  @doc "Gives a person the same access to every site of the team (or removes it)."
  def set_all(team, inviter, person_id, role) do
    %{sites: sites} = load(team)

    Enum.reduce_while(sites, :ok, fn site, :ok ->
      case set(team, inviter, person_id, site.id, role) do
        :ok -> {:cont, :ok}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  @doc """
  Turns a team member into a guest, so their access can be limited per
  site. They keep access to every site for now (editor stays editor,
  everyone else becomes viewer); you then remove what they should not see.
  """
  def limit_member(team, current_user, membership_id) do
    with %Membership{} = tm <- get_membership(team, membership_id),
         :ok <- check_limit_allowed(tm, current_user) do
      role = if tm.role in [:editor, :admin], do: :editor, else: :viewer
      sites = Repo.all(from(s in Site.regular(), where: s.team_id == ^team.id))
      now = NaiveDateTime.utc_now(:second)

      {:ok, _} =
        Repo.transaction(fn ->
          tm |> Ecto.Changeset.change(role: :guest) |> Repo.update!()

          Enum.each(sites, fn site ->
            tm
            |> GuestMembership.changeset(site, role)
            |> Repo.insert!(
              on_conflict: [set: [role: role, updated_at: now]],
              conflict_target: [:team_membership_id, :site_id]
            )
          end)
        end)

      :ok
    else
      nil -> {:error, "This person is no longer in the team."}
      {:error, _} = error -> error
    end
  end

  @doc "Turns a guest into a team member (viewer) who sees every site."
  def make_member(team, membership_id) do
    case get_membership(team, membership_id) do
      %Membership{role: :guest} = tm ->
        {:ok, _} =
          Repo.transaction(fn ->
            Repo.delete_all(from(gm in GuestMembership, where: gm.team_membership_id == ^tm.id))
            tm |> Ecto.Changeset.change(role: :viewer) |> Repo.update!()
          end)

        :ok

      _ ->
        {:error, "This person is no longer a guest of the team."}
    end
  end

  @doc """
  Adds a person to the selected sites. Guests who are already in the team
  get access right away; everyone else gets Plausible's invitation e-mail
  for each site.
  """
  def add_person(team, inviter, email, role, site_ids) when role in @roles do
    email = email |> String.trim() |> String.downcase()

    cond do
      not String.match?(email, ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/) ->
        {:error, "Please enter a valid e-mail address."}

      site_ids == [] ->
        {:error, "Please choose at least one site."}

      true ->
        existing = find_membership_by_email(team, email)

        case existing do
          %Membership{role: :guest} = tm ->
            Enum.each(site_ids, &set_guest(team, tm.id, fetch_site!(team, &1), role))
            {:ok, :granted}

          %Membership{} ->
            {:error, "#{email} is already a team member and sees every site."}

          nil ->
            results =
              Enum.map(site_ids, fn site_id ->
                site = fetch_site!(team, site_id)
                Teams.Invitations.InviteToSite.invite(site, inviter, email, role)
              end)

            case Enum.find(results, &match?({:error, _}, &1)) do
              nil -> {:ok, :invited}
              {:error, reason} -> {:error, invite_error(reason)}
            end
        end
    end
  end

  def add_person(_team, _inviter, _email, _role, _site_ids),
    do: {:error, "Please choose Viewer or Editor."}

  # ---------- helpers ----------

  defp set_guest(team, membership_id, site, role) do
    case get_membership(team, membership_id) do
      %Membership{role: :guest} = tm ->
        existing = Repo.get_by(GuestMembership, team_membership_id: tm.id, site_id: site.id)

        cond do
          role == :none and existing ->
            # Plausible's own removal (also drops the person from the team after their last site)
            tm = Repo.preload(tm, :user)
            Teams.Memberships.remove(site, tm.user)
            :ok

          role == :none ->
            :ok

          existing ->
            existing |> Ecto.Changeset.change(role: role) |> Repo.update!()
            :ok

          true ->
            tm |> GuestMembership.changeset(site, role) |> Repo.insert!()
            :ok
        end

      _ ->
        {:error, "This person is no longer a guest of the team."}
    end
  end

  defp set_invitation(team, inviter, email, site, role) do
    existing =
      Repo.one(
        from(gi in GuestInvitation,
          join: ti in assoc(gi, :team_invitation),
          where: ti.team_id == ^team.id and fragment("lower(?)", ti.email) == ^email,
          where: gi.site_id == ^site.id
        )
      )

    cond do
      role == :none and existing ->
        Teams.Invitations.remove_guest_invitation(existing)
        :ok

      role == :none ->
        :ok

      existing ->
        existing |> Ecto.Changeset.change(role: role) |> Repo.update!()
        :ok

      true ->
        case Teams.Invitations.InviteToSite.invite(site, inviter, email, role) do
          {:ok, _} -> :ok
          {:error, reason} -> {:error, invite_error(reason)}
        end
    end
  end

  defp check_limit_allowed(%Membership{role: :owner}, _),
    do: {:error, "Owners always see every site. Change their role first."}

  defp check_limit_allowed(%Membership{user_id: id}, %{id: id}),
    do: {:error, "You cannot limit your own access."}

  defp check_limit_allowed(%Membership{role: :guest}, _), do: {:error, "Already limited."}
  defp check_limit_allowed(_, _), do: :ok

  defp get_membership(team, id) do
    Repo.one(from(tm in Membership, where: tm.team_id == ^team.id and tm.id == ^id))
  end

  defp find_membership_by_email(team, email) do
    Repo.one(
      from(tm in Membership,
        join: u in assoc(tm, :user),
        where: tm.team_id == ^team.id and fragment("lower(?)", u.email) == ^email
      )
    )
  end

  defp fetch_site(team, site_id) do
    case Repo.one(from(s in Site.regular(), where: s.team_id == ^team.id and s.id == ^site_id)) do
      nil -> {:error, "This site is not part of the team."}
      site -> {:ok, site}
    end
  end

  defp fetch_site!(team, site_id) do
    {:ok, site} = fetch_site(team, site_id)
    site
  end

  defp parse_person("g-" <> id), do: {:guest, String.to_integer(id)}

  defp parse_person("i-" <> encoded) do
    case Base.url_decode64(encoded, padding: false) do
      {:ok, email} -> {:invitation, email}
      _ -> :unknown
    end
  end

  defp parse_person(_), do: :unknown

  defp invite_error(:already_a_member), do: "This person already has access."
  defp invite_error({:over_limit, n}), do: "The team member limit (#{n}) is reached."
  defp invite_error(:permission_denied), do: "You are not allowed to invite people."
  defp invite_error(%Ecto.Changeset{} = cs), do: "Could not invite: #{inspect(cs.errors)}"
  defp invite_error(other), do: "Could not invite (#{inspect(other)})."
end
