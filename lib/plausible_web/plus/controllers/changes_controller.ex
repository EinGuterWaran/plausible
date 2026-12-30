defmodule PlausibleWeb.Plus.ChangesController do
  @moduledoc """
  Plausible Plus: "What you shipped" (GitHub commits and their impact) for the dashboard.

  Commit messages can come from private repositories, so only members of the team see them:
  no guests of a single site, no public dashboards, no shared links.
  """
  use PlausibleWeb, :controller

  alias Plausible.Stats.Query
  alias Plausible.Teams.Memberships
  alias PlausiblePlus.{Changes, Github}

  @min_days 30
  @max_days 180

  plug(PlausibleWeb.Plugs.AuthorizeSiteAccess, [:owner, :admin, :editor, :viewer, :super_admin])
  plug(:team_members_only)

  # GET /api/stats/:domain/plus-changes (+ the usual period params of the dashboard)
  def index(conn, params) do
    site = conn.assigns.site
    repos = Github.repos(site)
    {from, to} = range(site, params)

    result =
      if repos == [], do: %{changes: [], quiet: 0}, else: Changes.list(site, from, to)

    json(conn, %{
      connected: repos != [],
      can_connect: conn.assigns.site_role in [:owner, :admin, :super_admin],
      syncing: Enum.any?(repos, &is_nil(&1.synced_at)),
      errors:
        for(%{error: error} = repo when is_binary(error) <- repos, do: "#{repo.repo}: #{error}"),
      repos: Enum.map(repos, & &1.repo),
      from: from,
      to: to,
      quiet: result.quiet,
      changes: Enum.map(result.changes, &present/1)
    })
  end

  # GET /api/stats/:domain/plus-changes/:date
  def show(conn, %{"date" => date}) do
    with {:ok, date} <- Date.from_iso8601(date),
         %{} = change <- Changes.details(conn.assigns.site, date) do
      json(
        conn,
        change
        |> present()
        |> Map.merge(Map.take(change, [:series, :sources, :top_pages, :today]))
      )
    else
      _ -> conn |> put_status(404) |> json(%{error: "No change on this day"})
    end
  end

  defp present(change) do
    %{
      from: change.from,
      date: change.date,
      title: change.title,
      pages: change.pages,
      site_wide: change.site_wide,
      nearby: change.nearby,
      effects: change.effects,
      headline: change.headline,
      commits: Enum.map(change.commits, &commit/1),
      quiet: Enum.map(change.quiet, &commit/1)
    }
  end

  defp commit(commit) do
    %{
      sha: String.slice(commit.sha, 0, 7),
      title: commit.title,
      author: commit.author,
      time: commit.local |> NaiveDateTime.truncate(:second) |> NaiveDateTime.to_iso8601(),
      pages: commit.pages,
      repo: commit.repo,
      url: "https://github.com/#{commit.repo}/commit/#{commit.sha}"
    }
  end

  defp team_members_only(%{assigns: %{site_role: :super_admin}} = conn, _), do: conn

  defp team_members_only(conn, _) do
    case Memberships.site_role(conn.assigns.site, conn.assigns[:current_user]) do
      {:ok, {:team_member, _}} -> conn
      _ -> conn |> put_status(404) |> json(%{error: "Not available"}) |> halt()
    end
  end

  # The period of the dashboard, but at least 30 days: on "Today" there would be nothing to
  # compare yet.
  defp range(site, params) do
    range = site |> Query.from(params) |> Query.date_range()
    today = Changes.today(site)
    # "Last 28 days" ends yesterday, but what was shipped today belongs to it
    to = if Date.diff(today, range.last) <= 1, do: today, else: range.last
    from = Enum.min([range.first, Date.add(to, 1 - @min_days)], Date)
    {Enum.max([from, Date.add(to, 1 - @max_days)], Date), to}
  end
end
