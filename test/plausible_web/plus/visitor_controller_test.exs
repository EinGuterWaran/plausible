defmodule PlausibleWeb.Plus.VisitorControllerTest do
  use PlausibleWeb.ConnCase

  import Ecto.Query

  describe "hour drilldown" do
    setup [:create_user, :log_in, :create_site]

    test "main graph of one hour has minute buckets and only that hour", %{conn: conn, site: site} do
      populate_stats(site, [
        build(:pageview, user_id: 1, timestamp: ~N[2021-01-01 14:05:00]),
        build(:pageview, user_id: 2, timestamp: ~N[2021-01-01 14:05:30]),
        build(:pageview, user_id: 3, timestamp: ~N[2021-01-01 14:40:00]),
        build(:pageview, user_id: 4, timestamp: ~N[2021-01-01 15:05:00])
      ])

      conn =
        get(
          conn,
          "/api/stats/#{site.domain}/main-graph?period=hour&date=2021-01-01&hour=14&interval=minute&metric=visitors"
        )

      assert %{"labels" => labels, "plot" => plot} = json_response(conn, 200)
      assert List.first(labels) == "2021-01-01 14:00:00"
      assert List.last(labels) == "2021-01-01 14:59:00"
      assert length(labels) == 60
      assert Enum.sum(plot) == 3
      assert Enum.at(plot, 5) == 2
      assert Enum.at(plot, 40) == 1
    end

    test "top stats and breakdowns only count the chosen hour", %{conn: conn, site: site} do
      populate_stats(site, [
        build(:pageview, user_id: 1, pathname: "/in", timestamp: ~N[2021-01-01 14:05:00]),
        build(:pageview, user_id: 2, pathname: "/out", timestamp: ~N[2021-01-01 15:05:00])
      ])

      conn =
        get(conn, "/api/stats/#{site.domain}/pages?period=hour&date=2021-01-01&hour=14")

      assert %{"results" => [%{"name" => "/in", "visitors" => 1}]} = json_response(conn, 200)
    end

    test "dashboard filters still apply inside the hour", %{conn: conn, site: site} do
      populate_stats(site, [
        build(:pageview,
          user_id: 1,
          country_code: "DE",
          timestamp: ~N[2021-01-01 14:05:00]
        ),
        build(:pageview,
          user_id: 2,
          country_code: "US",
          timestamp: ~N[2021-01-01 14:06:00]
        )
      ])

      filters = Jason.encode!([["is", "visit:country", ["DE"]]])

      conn =
        get(
          conn,
          "/api/stats/#{site.domain}/top-stats?period=hour&date=2021-01-01&hour=14&filters=#{URI.encode_www_form(filters)}"
        )

      assert %{"top_stats" => top_stats} = json_response(conn, 200)
      assert %{"value" => 1} = Enum.find(top_stats, &(&1["name"] == "Unique visitors"))
    end

    test "an invalid hour falls back to the first hour of the day", %{conn: conn, site: site} do
      populate_stats(site, [build(:pageview, timestamp: ~N[2021-01-01 00:10:00])])

      conn =
        get(
          conn,
          "/api/stats/#{site.domain}/main-graph?period=hour&date=2021-01-01&hour=99&interval=minute&metric=visitors"
        )

      assert %{"labels" => [first | _]} = json_response(conn, 200)
      assert first == "2021-01-01 00:00:00"
    end
  end

  describe "GET /api/stats/:domain/plus-visitors" do
    setup [:create_user, :log_in, :create_site]

    test "lists sessions newest first with their details", %{conn: conn, site: site} do
      populate_stats(site, [
        build(:pageview,
          user_id: 1,
          pathname: "/a",
          country_code: "DE",
          referrer_source: "Google",
          timestamp: ~N[2021-01-01 10:00:00]
        ),
        build(:pageview, user_id: 1, pathname: "/b", timestamp: ~N[2021-01-01 10:01:00]),
        build(:pageview, user_id: 2, pathname: "/c", timestamp: ~N[2021-01-01 11:00:00])
      ])

      conn = get(conn, "/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01")

      assert %{"sessions" => [newest, older], "has_more" => false} = json_response(conn, 200)

      assert newest["entry_page"] == "/c"
      assert newest["started_at"] == "2021-01-01T11:00:00"
      assert older["entry_page"] == "/a"
      assert older["exit_page"] == "/b"
      assert older["pageviews"] == 2
      assert older["country_code"] == "DE"
      assert older["source"] == "Google"
      assert older["visitor"] =~ ~r/^[0-9A-F]{4}$/
    end

    test "applies dashboard filters", %{conn: conn, site: site} do
      populate_stats(site, [
        build(:pageview, user_id: 1, country_code: "DE", timestamp: ~N[2021-01-01 10:00:00]),
        build(:pageview, user_id: 2, country_code: "US", timestamp: ~N[2021-01-01 11:00:00])
      ])

      filters = Jason.encode!([["is", "visit:country", ["DE"]]])

      conn =
        get(
          conn,
          "/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01&filters=#{URI.encode_www_form(filters)}"
        )

      assert %{"sessions" => [%{"country_code" => "DE"}]} = json_response(conn, 200)
    end

    test "paginates", %{conn: conn, site: site} do
      populate_stats(
        site,
        for i <- 1..3 do
          build(:pageview,
            user_id: i,
            timestamp: NaiveDateTime.new!(~D[2021-01-01], Time.new!(10, i, 0))
          )
        end
      )

      conn1 =
        get(conn, "/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01&limit=2")

      assert %{"sessions" => [_, _], "has_more" => true} = json_response(conn1, 200)

      conn2 =
        get(
          conn,
          "/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01&limit=2&page=2"
        )

      assert %{"sessions" => [_], "has_more" => false} = json_response(conn2, 200)
    end

    test "shows times in the site time zone", %{conn: conn, site: site} do
      Plausible.Site.changeset(site, %{timezone: "Europe/Berlin"}) |> Plausible.Repo.update()

      populate_stats(site, [build(:pageview, user_id: 1, timestamp: ~N[2021-01-01 10:00:00])])

      conn = get(conn, "/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01")

      assert %{"sessions" => [%{"started_at" => "2021-01-01T11:00:00"}]} =
               json_response(conn, 200)
    end
  end

  describe "GET /api/stats/:domain/plus-sessions/:session_id" do
    setup [:create_user, :log_in, :create_site]

    test "returns the journey of a session in order", %{conn: conn, site: site} do
      populate_stats(site, [
        build(:pageview, user_id: 1, pathname: "/", timestamp: ~N[2021-01-01 10:00:00]),
        build(:pageview, user_id: 1, pathname: "/pricing", timestamp: ~N[2021-01-01 10:00:20]),
        build(:event,
          name: "Signup",
          user_id: 1,
          pathname: "/pricing",
          timestamp: ~N[2021-01-01 10:01:00]
        ),
        build(:pageview, user_id: 2, pathname: "/other", timestamp: ~N[2021-01-01 10:05:00])
      ])

      conn1 = get(conn, "/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01")
      assert %{"sessions" => sessions} = json_response(conn1, 200)
      session = Enum.find(sessions, &(&1["entry_page"] == "/"))

      conn2 = get(conn, "/api/stats/#{site.domain}/plus-sessions/#{session["session_id"]}")
      assert %{"events" => events} = json_response(conn2, 200)

      assert Enum.map(events, &{&1["name"], &1["pathname"]}) == [
               {"pageview", "/"},
               {"pageview", "/pricing"},
               {"Signup", "/pricing"}
             ]

      assert Enum.map(events, & &1["seconds_since_previous"]) == [nil, 20, 40]
    end

    test "404 for unknown or malformed session ids", %{conn: conn, site: site} do
      assert conn |> get("/api/stats/#{site.domain}/plus-sessions/123456") |> json_response(404)
      assert conn |> get("/api/stats/#{site.domain}/plus-sessions/abc") |> json_response(404)
      assert conn |> get("/api/stats/#{site.domain}/plus-sessions/-1") |> json_response(404)
    end

    test "never returns a session of another site", %{conn: conn, site: site} do
      other_site = new_site()

      populate_stats(other_site, [
        build(:pageview, user_id: 1, timestamp: ~N[2021-01-01 10:00:00])
      ])

      session_id =
        Plausible.ClickhouseRepo.one(
          from(e in "events_v2",
            where: e.site_id == ^other_site.id,
            select: e.session_id,
            limit: 1
          )
        )

      assert conn
             |> get("/api/stats/#{site.domain}/plus-sessions/#{session_id}")
             |> json_response(404)
    end
  end

  describe "access" do
    test "public dashboards do not expose visitors", %{conn: conn} do
      site = new_site(public: true)
      populate_stats(site, [build(:pageview, timestamp: ~N[2021-01-01 10:00:00])])

      conn = get(conn, "/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01")

      assert conn.status in [401, 403, 404]
    end
  end

  describe "access for other teams" do
    setup [:create_user, :log_in]

    test "members of another team cannot read the visitors", %{conn: conn} do
      other_site = new_site()

      conn = get(conn, "/api/stats/#{other_site.domain}/plus-visitors?period=day")

      assert conn.status in [401, 403, 404]
    end
  end
end
