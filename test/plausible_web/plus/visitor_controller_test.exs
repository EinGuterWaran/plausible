defmodule PlausibleWeb.Plus.VisitorControllerTest do
  use PlausibleWeb.ConnCase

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

    defp visitors(conn, site, params \\ "") do
      conn
      |> get("/api/stats/#{site.domain}/plus-visitors?period=day&date=2021-01-01#{params}")
      |> json_response(200)
    end

    test "has one row per visitor with source and path, last seen first", %{
      conn: conn,
      site: site
    } do
      {:ok, _} = Plausible.Goals.create(site, %{"event_name" => "Signup"})

      populate_stats(site, [
        build(:pageview,
          user_id: 1,
          pathname: "/a",
          country_code: "DE",
          referrer_source: "Google",
          timestamp: ~N[2021-01-01 10:00:00]
        ),
        build(:pageview, user_id: 1, pathname: "/b", timestamp: ~N[2021-01-01 10:01:00]),
        build(:event, user_id: 1, name: "Signup", timestamp: ~N[2021-01-01 10:02:00]),
        # second visit of the same visitor
        build(:pageview, user_id: 1, pathname: "/c", timestamp: ~N[2021-01-01 15:00:00]),
        build(:pageview, user_id: 2, pathname: "/d", timestamp: ~N[2021-01-01 11:00:00])
      ])

      assert %{"visitors" => [first, second], "has_more" => false, "counts" => counts} =
               visitors(conn, site)

      assert first["id"] == "1"
      assert first["visits"] == 2
      assert first["pageviews"] == 3
      assert first["source"] == "Google"
      assert first["country"] == "Germany"
      assert first["converted"]
      assert first["last_seen"] == "2021-01-01T15:00:00"

      assert first["steps"] == [
               %{"type" => "page", "label" => "/a"},
               %{"type" => "page", "label" => "/b"},
               %{"type" => "goal", "label" => "Signup"},
               %{"type" => "page", "label" => "/c"}
             ]

      assert second["id"] == "2"
      assert counts == %{"all" => 2, "engaged" => 1, "converted" => 1}
    end

    test "segments", %{conn: conn, site: site} do
      {:ok, _} = Plausible.Goals.create(site, %{"event_name" => "Signup"})
      {:ok, _} = Plausible.Goals.create(site, %{"page_path" => "/"})

      populate_stats(site, [
        build(:pageview, user_id: 1, pathname: "/", timestamp: ~N[2021-01-01 10:00:00]),
        build(:pageview, user_id: 2, pathname: "/", timestamp: ~N[2021-01-01 10:00:00]),
        build(:pageview, user_id: 2, pathname: "/x", timestamp: ~N[2021-01-01 10:00:05]),
        build(:pageview, user_id: 3, pathname: "/", timestamp: ~N[2021-01-01 10:00:00]),
        build(:event, user_id: 3, name: "Signup", timestamp: ~N[2021-01-01 10:00:01])
      ])

      ids = fn segment ->
        conn
        |> visitors(site, "&segment=#{segment}")
        |> Map.get("visitors")
        |> Enum.map(& &1["id"])
      end

      assert Enum.sort(ids.("all")) == ["1", "2", "3"]
      assert Enum.sort(ids.("engaged")) == ["2", "3"]
      # the page goal "/" does not make everybody a conversion
      assert ids.("converted") == ["3"]
    end

    test "without event goals there is no count for them", %{conn: conn, site: site} do
      populate_stats(site, [build(:pageview, timestamp: ~N[2021-01-01 10:00:00])])
      assert %{"counts" => %{"all" => 1, "converted" => nil}} = visitors(conn, site)
    end

    test "shortens long paths", %{conn: conn, site: site} do
      populate_stats(
        site,
        for i <- 1..10 do
          build(:pageview,
            user_id: 1,
            pathname: "/#{i}",
            timestamp: NaiveDateTime.add(~N[2021-01-01 10:00:00], i * 60)
          )
        end
      )

      assert %{"visitors" => [%{"steps" => steps, "more_steps" => 5}]} = visitors(conn, site)
      assert Enum.map(steps, & &1["label"]) == ["/1", "/2", "/8", "/9", "/10"]
    end

    test "applies dashboard filters", %{conn: conn, site: site} do
      populate_stats(site, [
        build(:pageview, user_id: 1, country_code: "DE", timestamp: ~N[2021-01-01 10:00:00]),
        build(:pageview, user_id: 2, country_code: "US", timestamp: ~N[2021-01-01 11:00:00])
      ])

      filters = Jason.encode!([["is", "visit:country", ["DE"]]])

      assert %{"visitors" => [%{"country_code" => "DE"}], "counts" => %{"all" => 1}} =
               visitors(conn, site, "&filters=#{URI.encode_www_form(filters)}")
    end

    test "applies filters on pages, goals and properties", %{conn: conn, site: site} do
      {:ok, _} = Plausible.Goals.create(site, %{"event_name" => "Signup"})

      populate_stats(site, [
        build(:pageview, user_id: 1, pathname: "/a", timestamp: ~N[2021-01-01 10:00:00]),
        build(:pageview, user_id: 2, pathname: "/b", timestamp: ~N[2021-01-01 10:00:00]),
        build(:pageview, user_id: 2, pathname: "/a", timestamp: ~N[2021-01-01 10:01:00]),
        build(:pageview, user_id: 3, pathname: "/c", timestamp: ~N[2021-01-01 10:00:00]),
        build(:event,
          user_id: 3,
          name: "Signup",
          "meta.key": ["plan"],
          "meta.value": ["pro"],
          timestamp: ~N[2021-01-01 10:00:05]
        )
      ])

      for {filter, expected} <- [
            {["is", "event:page", ["/a"]], ["1", "2"]},
            {["is_not", "event:page", ["/a"]], ["2", "3"]},
            {["is", "event:goal", ["Signup"]], ["3"]},
            {["is", "event:props:plan", ["pro"]], ["3"]},
            {["is", "visit:entry_page", ["/b"]], ["2"]},
            {["has_not_done", ["is", "event:goal", ["Signup"]]], ["1", "2"]}
          ] do
        params = "&filters=#{URI.encode_www_form(Jason.encode!([filter]))}"
        result = visitors(conn, site, params)

        assert result["visitors"] |> Enum.map(& &1["id"]) |> Enum.sort() == expected
        assert result["counts"]["all"] == length(expected)

        bots =
          conn
          |> get("/api/stats/#{site.domain}/plus-bots?period=day&date=2021-01-01#{params}")
          |> json_response(200)

        assert bots["visitors"] == length(expected)
      end
    end

    test "filters look at the final state of a visit", %{conn: conn, site: site} do
      # the visit starts with a click, its entry page is only known after the pageview
      populate_stats(site, [
        build(:event,
          user_id: 1,
          name: "Click",
          pathname: "/a",
          timestamp: ~N[2021-01-01 10:00:00]
        ),
        build(:pageview, user_id: 1, pathname: "/a", timestamp: ~N[2021-01-01 10:00:05]),
        build(:pageview, user_id: 2, pathname: "/b", timestamp: ~N[2021-01-01 10:00:00])
      ])

      filter = URI.encode_www_form(Jason.encode!([["is_not", "visit:entry_page", ["/a"]]]))
      result = visitors(conn, site, "&filters=#{filter}")

      assert Enum.map(result["visitors"], & &1["id"]) == ["2"]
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

      assert %{"visitors" => [_, _], "has_more" => true} = visitors(conn, site, "&limit=2")

      assert %{"visitors" => [_], "has_more" => false, "counts" => nil} =
               visitors(conn, site, "&limit=2&page=2")
    end

    test "shows times in the site time zone", %{conn: conn, site: site} do
      Plausible.Site.changeset(site, %{timezone: "Europe/Berlin"}) |> Plausible.Repo.update()
      populate_stats(site, [build(:pageview, user_id: 1, timestamp: ~N[2021-01-01 10:00:00])])

      assert %{"visitors" => [%{"last_seen" => "2021-01-01T11:00:00"}]} = visitors(conn, site)
    end
  end

  describe "GET /api/stats/:domain/plus-visitors/:visitor_id" do
    setup [:create_user, :log_in, :create_site]

    test "returns the journey by visit, without engagement events", %{conn: conn, site: site} do
      {:ok, _} = Plausible.Goals.create(site, %{"event_name" => "Signup"})

      populate_stats(site, [
        build(:pageview,
          user_id: 1,
          pathname: "/",
          referrer_source: "Google",
          timestamp: ~N[2021-01-01 10:00:00]
        ),
        build(:engagement,
          user_id: 1,
          pathname: "/",
          engagement_time: 18_000,
          scroll_depth: 60,
          timestamp: ~N[2021-01-01 10:00:20]
        ),
        build(:pageview, user_id: 1, pathname: "/pricing", timestamp: ~N[2021-01-01 10:00:20]),
        build(:event,
          name: "Signup",
          user_id: 1,
          pathname: "/pricing",
          "meta.key": ["plan"],
          "meta.value": ["pro"],
          timestamp: ~N[2021-01-01 10:01:00]
        ),
        build(:pageview, user_id: 1, pathname: "/later", timestamp: ~N[2021-01-01 15:00:00]),
        build(:pageview, user_id: 2, pathname: "/other", timestamp: ~N[2021-01-01 10:05:00])
      ])

      assert %{"visits" => [first, second], "online" => false, "pageviews" => 3} =
               conn
               |> get("/api/stats/#{site.domain}/plus-visitors/1?date=2021-01-01")
               |> json_response(200)

      assert first["source"] == "Google"
      assert first["duration"] == 60

      assert [
               %{"type" => "page", "pathname" => "/", "seconds" => 18, "scroll_depth" => 60},
               %{"type" => "page", "pathname" => "/pricing", "seconds" => nil},
               %{"type" => "goal", "name" => "Signup", "props" => [%{"key" => "plan"}]}
             ] = first["events"]

      assert [%{"pathname" => "/later"}] = second["events"]
    end

    test "404 for unknown or malformed ids and dates", %{conn: conn, site: site} do
      for path <- ["123?date=2021-01-01", "abc?date=2021-01-01", "-1?date=2021-01-01", "1"] do
        assert conn
               |> get("/api/stats/#{site.domain}/plus-visitors/#{path}")
               |> json_response(404)
      end
    end

    test "never returns a visitor of another site", %{conn: conn, site: site} do
      other_site = new_site()

      populate_stats(other_site, [
        build(:pageview, user_id: 1, timestamp: ~N[2021-01-01 10:00:00])
      ])

      assert conn
             |> get("/api/stats/#{site.domain}/plus-visitors/1?date=2021-01-01")
             |> json_response(404)
    end
  end

  describe "GET /api/stats/:domain/plus-globe" do
    setup [:create_user, :log_in, :create_site]

    test "returns visitors with a place and their events", %{conn: conn, site: site} do
      now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

      populate_stats(site, [
        build(:pageview,
          user_id: 1,
          pathname: "/a",
          country_code: "DE",
          city_geoname_id: 2_950_159,
          timestamp: NaiveDateTime.add(now, -60)
        ),
        build(:pageview,
          user_id: 2,
          pathname: "/b",
          country_code: "SG",
          timestamp: NaiveDateTime.add(now, -7200)
        ),
        build(:pageview, user_id: 3, timestamp: NaiveDateTime.add(now, -30 * 3600))
      ])

      assert %{"visitors" => [sg, berlin], "events" => events, "now" => server_now} =
               conn |> get("/api/stats/#{site.domain}/plus-globe") |> json_response(200)

      assert %{"country" => "Singapore", "approximate" => true} = sg

      assert %{"city" => "Berlin", "approximate" => false, "lat" => 52.52, "lng" => 13.41} =
               berlin

      assert Enum.map(events, & &1["label"]) == ["/b", "/a"]

      assert %{"events" => [%{"label" => "/a"}]} =
               conn
               |> get("/api/stats/#{site.domain}/plus-globe?since=#{server_now - 120}")
               |> json_response(200)
    end
  end

  describe "access" do
    test "public dashboards do not expose visitors", %{conn: conn} do
      site = new_site(public: true)
      populate_stats(site, [build(:pageview, timestamp: ~N[2021-01-01 10:00:00])])

      for path <- [
            "plus-visitors",
            "plus-visitors/1?date=2021-01-01",
            "plus-globe",
            "plus-changes"
          ] do
        assert get(conn, "/api/stats/#{site.domain}/#{path}").status in [401, 403, 404]
      end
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
