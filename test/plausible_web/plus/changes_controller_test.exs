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

  test "new landing pages with a high bounce rate are no worse site, neighbouring days are one release",
       %{conn: conn, site: site} do
    today = Date.utc_today()

    # the home page has ups and downs and always sends an event, the new blog posts never do
    events =
      for days_ago <- 1..30,
          {page, visitors} <- [
            {"/", 10 + rem(days_ago * 7, 23)},
            {"/blog/post", if(days_ago < 15, do: 3 + rem(days_ago * 11, 37), else: 0)}
          ],
          i <- 1..visitors//1,
          name <- if(page == "/", do: ["pageview", "API"], else: ["pageview"]) do
        build(:event,
          name: name,
          user_id: days_ago * 1000 + i + if(page == "/", do: 0, else: 500),
          pathname: page,
          timestamp: NaiveDateTime.new!(Date.add(today, -days_ago), Time.new!(12, i, 0))
        )
      end

    site
    |> Ecto.Changeset.change(native_stats_start_at: ~N[2020-01-01 00:00:00])
    |> Plausible.Repo.update!()

    insert(:goal, site: site, event_name: "API")
    populate_stats(site, events)
    add_commit(site, 16, "Blog", ["scripts/blog.ts", "lib/x.js"])
    add_commit(site, 15, "Blog images", ["lib/y.js"])

    Plausible.Repo.query!("UPDATE plausible_plus.site_repos SET page_map = $1", [
      %{"scripts/blog.ts" => ["/blog/**"]}
    ])

    assert %{"changes" => changes} =
             conn
             |> get("/api/stats/#{site.domain}/plus-changes?period=day")
             |> json_response(200)

    assert [%{"from" => from, "date" => date, "commits" => [_, _]} = release] = changes
    assert from == Date.to_iso8601(Date.add(today, -16))
    assert date == Date.to_iso8601(Date.add(today, -15))

    verdicts = Map.new(release["effects"], &{{&1["scope"], &1["metric"]}, &1["verdict"]})
    assert verdicts[{"/blog/**", "visitors"}] == "new"
    assert verdicts[{"site", "visitors"}] == "up"
    assert verdicts[{"site", "bounce_rate"}] == "mix"
    assert verdicts[{"site", "conversion_rate"}] == "mix"

    # the first day opens the release too
    assert %{"date" => ^date, "from" => ^from} =
             conn
             |> get("/api/stats/#{site.domain}/plus-changes/#{from}")
             |> json_response(200)
  end

  test "works for a site with imported stats", %{conn: conn, site: site} do
    today = Date.utc_today()

    import =
      insert(:site_import, site: site, start_date: Date.add(today, -60), end_date: today)

    populate_stats(site, import.id, [
      build(:imported_visitors, date: Date.add(today, -20), visitors: 10, bounces: 3, visits: 12),
      build(:pageview, timestamp: NaiveDateTime.new!(Date.add(today, -2), ~T[12:00:00]))
    ])

    add_commit(site, 10, "feat: New home page", ["app/page.tsx"])

    assert %{"changes" => [%{"title" => "New home page"}]} =
             conn
             |> get("/api/stats/#{site.domain}/plus-changes?period=day")
             |> json_response(200)
  end

  test "guests of a single site do not see commits", %{conn: conn, user: user} do
    site = new_site()
    add_guest(site, user: user, role: :editor)
    add_commit(site, 1, "Secret", ["a.js"])

    assert conn |> get("/api/stats/#{site.domain}/plus-visitors?period=day") |> json_response(200)
    assert conn |> get("/api/stats/#{site.domain}/plus-changes?period=day") |> json_response(404)
  end
end
