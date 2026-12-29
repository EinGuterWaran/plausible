defmodule PlausibleWeb.Plus.ChangesControllerTest do
  use PlausibleWeb.ConnCase

  setup [:create_user, :log_in, :create_site]

  defp add_commit(site, days_ago, message, files) do
    %{rows: [[id]]} =
      Plausible.Repo.query!(
        """
        INSERT INTO plausible_plus.site_repos (site_id, repo, branch, synced_at)
        VALUES ($1, 'ada/site', 'main', now())
        ON CONFLICT (site_id, lower(repo)) DO UPDATE SET branch = 'main' RETURNING id
        """,
        [site.id]
      )

    at = NaiveDateTime.utc_now() |> NaiveDateTime.add(-days_ago * 86_400)

    Plausible.Repo.query!(
      """
      INSERT INTO plausible_plus.commits (site_repo_id, sha, message, author, shipped_at, files)
      VALUES ($1, $2, $3, 'Ada', $4, $5)
      """,
      [id, "sha#{System.unique_integer([:positive])}", message, at, files]
    )
  end

  test "without a repository", %{conn: conn, site: site} do
    assert %{"connected" => false, "can_connect" => true, "changes" => []} =
             conn
             |> get("/api/stats/#{site.domain}/plus-changes?period=day")
             |> json_response(200)
  end

  test "lists changes by day with their effect, and the details of one", %{conn: conn, site: site} do
    today = Date.utc_today()

    events =
      for days_ago <- 1..30, i <- 1..if(days_ago < 10, do: 24, else: 8) do
        build(:pageview,
          user_id: days_ago * 100 + i,
          pathname: "/pricing",
          referrer_source: if(i > 8, do: "Google", else: ""),
          timestamp: NaiveDateTime.new!(Date.add(today, -days_ago), Time.new!(12, i, 0))
        )
      end

    site
    |> Ecto.Changeset.change(native_stats_start_at: ~N[2020-01-01 00:00:00])
    |> Plausible.Repo.update!()

    populate_stats(site, events)
    add_commit(site, 10, "feat: New pricing page", ["app/pricing/page.tsx"])
    add_commit(site, 10, "chore: lint", ["app/pricing/page.tsx"])
    add_commit(site, 1, "Add footer", ["components/footer.tsx"])

    assert %{"connected" => true, "quiet" => 1, "changes" => [footer, pricing]} =
             conn
             |> get("/api/stats/#{site.domain}/plus-changes?period=day")
             |> json_response(200)

    assert %{"title" => "Add footer", "headline" => %{"verdict" => "too_early"}} = footer
    assert %{"title" => "New pricing page", "pages" => ["/pricing"], "commits" => [_]} = pricing

    assert %{"scope" => "site", "metric" => "visitors", "before" => 8.0, "after" => 24.0} =
             Enum.find(
               pricing["effects"],
               &(&1["scope"] == "site" and &1["metric"] == "visitors")
             )

    details =
      conn
      |> get("/api/stats/#{site.domain}/plus-changes/#{pricing["date"]}")
      |> json_response(200)

    assert details["headline"] == pricing["headline"]
    assert %{"name" => "Google", "before" => +0.0, "after" => 16.0} = hd(details["sources"])
    assert length(details["series"]["dates"]) == length(details["series"]["site"])
  end

  test "guests of a single site do not see commits", %{conn: conn, user: user} do
    site = new_site()
    add_guest(site, user: user, role: :editor)
    add_commit(site, 1, "Secret", ["a.js"])

    assert conn |> get("/api/stats/#{site.domain}/plus-visitors?period=day") |> json_response(200)
    assert conn |> get("/api/stats/#{site.domain}/plus-changes?period=day") |> json_response(404)
  end
end
