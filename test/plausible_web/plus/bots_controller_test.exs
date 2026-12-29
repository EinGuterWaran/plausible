defmodule PlausibleWeb.Plus.BotsControllerTest do
  use PlausibleWeb.ConnCase

  setup [:create_user, :log_in, :create_site]

  @params "period=day&date=2021-01-01"

  # user 1 is a bot, the others are not
  defp populate(site) do
    populate_stats(site, [
      build(:pageview, user_id: 1, pathname: "/bot", timestamp: ~N[2021-01-01 10:00:00]),
      # stayed for a moment
      build(:pageview, user_id: 2, pathname: "/a", timestamp: ~N[2021-01-01 10:00:00]),
      build(:engagement,
        user_id: 2,
        pathname: "/a",
        engagement_time: 4000,
        scroll_depth: 20,
        timestamp: ~N[2021-01-01 10:00:04]
      ),
      # left at once, but came from somewhere
      build(:pageview,
        user_id: 3,
        pathname: "/a",
        referrer_source: "Google",
        timestamp: ~N[2021-01-01 10:00:00]
      ),
      # two pages
      build(:pageview, user_id: 4, pathname: "/a", timestamp: ~N[2021-01-01 10:00:00]),
      build(:pageview, user_id: 4, pathname: "/b", timestamp: ~N[2021-01-01 10:01:00])
    ])
  end

  defp put_bots(conn, site, body),
    do: put(conn, "/api/stats/#{site.domain}/plus-bots", body)

  defp visitors(conn, site) do
    conn
    |> get("/api/stats/#{site.domain}/top-stats?#{@params}")
    |> json_response(200)
    |> Map.get("top_stats")
    |> Enum.find(&(&1["name"] == "Unique visitors"))
    |> Map.get("value")
  end

  test "counts bots and hides them everywhere when switched on", %{conn: conn, site: site} do
    populate(site)

    state = fn ->
      conn |> get("/api/stats/#{site.domain}/plus-bots?#{@params}") |> json_response(200)
    end

    assert %{"enabled" => false, "visitors" => 4, "bots" => 1, "can_edit" => true} = state.()
    assert visitors(conn, site) == 4

    assert conn |> put_bots(site, %{enabled: true}) |> json_response(200)

    # the count stays visible, the numbers change
    assert %{"enabled" => true, "visitors" => 4, "bots" => 1} = state.()
    assert visitors(conn, site) == 3

    pages =
      conn |> get("/api/stats/#{site.domain}/pages?#{@params}") |> json_response(200)

    assert pages["results"] |> Enum.map(& &1["name"]) |> Enum.sort() == ["/a", "/b"]

    log =
      conn |> get("/api/stats/#{site.domain}/plus-visitors?#{@params}") |> json_response(200)

    assert log["counts"]["all"] == 3

    # Stats API v2, used by Claude
    {:ok, query} =
      Plausible.Stats.Query.parse_and_build(site, %{
        "site_id" => site.domain,
        "metrics" => ["visitors", "bounce_rate"],
        "date_range" => ["2021-01-01", "2021-01-01"]
      })

    assert %{results: [%{metrics: [3, _]}]} = Plausible.Stats.query(site, query)

    assert conn |> put_bots(site, %{enabled: false}) |> json_response(200)
    assert visitors(conn, site) == 4
  end

  test "does not judge somebody who just arrived", %{conn: conn, site: site} do
    now = NaiveDateTime.utc_now()

    populate_stats(site, [
      build(:pageview, user_id: 1, timestamp: NaiveDateTime.add(now, -5, :minute)),
      build(:pageview, user_id: 2, timestamp: NaiveDateTime.add(now, -3, :hour))
    ])

    PlausiblePlus.Bots.enable([site.id])

    assert %{"visitors" => 2, "bots" => 1} =
             conn
             |> get("/api/stats/#{site.domain}/plus-bots?period=28d&with_imported=false")
             |> json_response(200)
             |> then(fn r -> if r["visitors"] == 0, do: today(conn, site), else: r end)

    globe = conn |> get("/api/stats/#{site.domain}/plus-globe") |> json_response(200)
    assert Enum.map(globe["visitors"], & &1["id"]) == ["1"]

    assert %{visitors: 1} =
             [site]
             |> Plausible.Stats.Clickhouse.last_24h_visitors_hourly_intervals()
             |> Map.fetch!(site.domain)
  end

  # "last 28 days" ends yesterday
  defp today(conn, site),
    do:
      conn
      |> get(
        "/api/stats/#{site.domain}/plus-bots?period=7d&date=#{Date.add(Date.utc_today(), 1)}"
      )
      |> json_response(200)

  test "funnels leave them out as well", %{site: site} do
    populate(site)
    {:ok, a} = Plausible.Goals.create(site, %{"page_path" => "/*"})
    {:ok, b} = Plausible.Goals.create(site, %{"page_path" => "/b"})

    funnel = %PlausiblePlus.Funnel{
      site_id: site.id,
      name: "x",
      scope: "session",
      mode: "sequential",
      steps: [%{"goal_id" => a.id}, %{"goal_id" => b.id}]
    }

    run = fn ->
      PlausiblePlus.Funnels.run(site, funnel, ~U[2021-01-01 00:00:00Z], ~U[2021-01-01 23:59:59Z])
    end

    assert run.().entered == 4
    PlausiblePlus.Bots.enable([site.id])
    assert run.().entered == 3
  end

  test "all sites of the team, but no others", %{conn: conn, site: site, user: user} do
    second = new_site(owner: user)
    stranger = new_site()

    assert conn |> put_bots(site, %{enabled: true, all_sites: true}) |> json_response(200)
    assert PlausiblePlus.Bots.enabled?(second)
    refute PlausiblePlus.Bots.enabled?(stranger)
  end

  test "viewers cannot change it, editors only their site", %{conn: conn, user: user} do
    site = new_site()
    add_guest(site, user: user, role: :viewer)
    assert conn |> put_bots(site, %{enabled: true}) |> json_response(403)

    site = new_site()
    add_guest(site, user: user, role: :editor)
    assert conn |> put_bots(site, %{enabled: true, all_sites: true}) |> json_response(403)
    assert conn |> put_bots(site, %{enabled: true}) |> json_response(200)
  end
end
