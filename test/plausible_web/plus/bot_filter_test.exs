defmodule PlausibleWeb.Plus.BotFilterTest do
  # not async: changes the default for everybody
  use PlausibleWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias PlausiblePlus.Bots

  setup [:create_user, :log_in]

  setup do
    Application.put_env(:plausible, :plus_hide_bots_by_default, true)
    on_exit(fn -> Application.put_env(:plausible, :plus_hide_bots_by_default, false) end)
  end

  # two visitors a site, one of them a bot
  defp site_with_bot(user) do
    site = new_site(owner: user)
    at = NaiveDateTime.utc_now() |> NaiveDateTime.add(-3, :hour)

    populate_stats(site, [
      build(:pageview, user_id: 1, timestamp: at),
      build(:pageview, user_id: 2, referrer_source: "Google", timestamp: at)
    ])

    site
  end

  defp card_visitors(lv, site) do
    lv |> render() |> text_of_element("li[data-domain='#{site.domain}'] p.font-bold")
  end

  defp switch(lv), do: lv |> element("[data-test-id=plus-bot-filter-switch]") |> render_click()

  test "bots are hidden unless a site opts out", %{user: user} do
    a = new_site(owner: user)
    b = new_site(owner: user)

    assert Enum.sort(Bots.enabled_ids([a.id, b.id])) == Enum.sort([a.id, b.id])
    Bots.disable([a.id])
    assert Bots.enabled_ids([a.id, b.id]) == [b.id]
    Bots.enable([a.id])
    assert Bots.enabled?(a)
  end

  test "the sites page hides bots, the switch shows them on all sites", %{conn: conn, user: user} do
    a = site_with_bot(user)
    b = site_with_bot(user)
    stranger = new_site()

    {:ok, lv, _} = live(conn, "/sites")
    assert render_async(lv) =~ "2 bots hidden"
    assert text(render(lv)) =~ "On for all 2 sites"
    assert text(render(lv)) =~ "2 of 4 visitors in this period look like bots (50%)."
    assert card_visitors(lv, a) == "1"

    switch(lv)
    assert text(render(lv)) =~ "Off for all sites"
    refute render(lv) =~ "2 bots hidden"
    assert card_visitors(lv, a) == "2"
    assert card_visitors(lv, b) == "2"
    assert Bots.enabled?(stranger)

    switch(lv)
    assert card_visitors(lv, a) == "1"
  end

  test "the longer ranges change at once, too", %{conn: conn, user: user} do
    site = site_with_bot(user)
    PlausiblePlus.SitePeriod.put(user, "30d")

    {:ok, lv, _} = live(conn, "/sites")
    assert render_async(lv) =~ "1 bot hidden"
    assert card_visitors(lv, site) == "1"
    switch(lv)
    assert card_visitors(lv, site) == "2"
  end

  test "sites that opted out are named, the switch brings them back", %{conn: conn, user: user} do
    a = site_with_bot(user)
    _b = site_with_bot(user)
    Bots.disable([a.id])

    {:ok, lv, _} = live(conn, "/sites")
    assert render_async(lv) =~ "1 bot hidden"
    assert text(render(lv)) =~ "On for 1 of 2 sites"
    switch(lv)
    assert Bots.enabled?(a)
  end

  test "with a label only its sites change", %{conn: conn, user: user} do
    a = site_with_bot(user)
    b = site_with_bot(user)
    team = team_of(user)
    {:ok, _} = PlausiblePlus.SiteLabels.create(team, "Shops")
    [label] = PlausiblePlus.SiteLabels.list(team)
    PlausiblePlus.SiteLabels.toggle(team, label.id, a.id, true)
    PlausiblePlus.SiteLabels.select(user, label.id)

    {:ok, lv, _} = live(conn, "/sites")
    assert text(render_async(lv)) =~ "On for 1 site in Shops"
    switch(lv)
    refute Bots.enabled?(a)
    assert Bots.enabled?(b)
  end

  test "viewers of the team see it, but cannot change it", %{conn: conn, user: user} do
    site = site_with_bot(new_user())
    add_member(site.team, user: user, role: :viewer)
    team = Plausible.Teams.complete_setup(site.team)

    {:ok, lv, _} = conn |> set_current_team(team) |> live("/sites")
    assert text(render(lv)) =~ "Owners and admins of the team can change this."
    assert has_element?(lv, "[data-test-id=plus-bot-filter-switch][disabled]")
    lv |> with_target("#plus-bot-filter") |> render_click("toggle")
    assert Bots.enabled?(site)
  end
end
