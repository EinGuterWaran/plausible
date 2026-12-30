defmodule PlausibleWeb.Plus.MainGoalsTest do
  use PlausibleWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  alias PlausiblePlus.{MainGoals, Mcp}

  setup [:create_user, :log_in, :create_site]

  defp names(site), do: site |> MainGoals.for_site() |> Enum.map(& &1.display_name) |> Enum.sort()

  setup %{site: site} do
    for name <- ["404", "Signup", "Seen"], do: insert(:goal, site: site, event_name: name)
    insert(:goal, site: site, page_path: "/thanks")
    :ok
  end

  test "without a choice all custom events count, except 404", %{site: site} do
    assert names(site) == ["Seen", "Signup"]
  end

  test "stars in the settings", %{conn: conn, site: site} do
    {:ok, view, html} =
      live_isolated(conn, PlausibleWeb.Live.GoalSettings,
        session: %{"site_id" => site.id, "domain" => site.domain}
      )

    assert html =~ "Goals with a star count"
    signup = Enum.find(Plausible.Goals.for_site(site), &(&1.event_name == "Signup"))
    star = element(view, "#main-goal-#{signup.id}")

    assert render(star) =~ ~s(aria-pressed="false")
    assert render_click(star) =~ ~s(aria-pressed="true")
    assert names(site) == ["Signup"]

    assert render_click(star) =~ ~s(aria-pressed="false")
    assert names(site) == ["Seen", "Signup"]
  end

  test "Claude can set them", %{user: user, site: site} do
    args = %{"site" => site.domain, "goals" => ["Signup", "Visit /thanks"]}
    assert {:ok, _} = Mcp.call(user, "set_main_goals", args)
    assert names(site) == ["Signup", "Visit /thanks"]

    {:ok, goals} = Mcp.call(user, "list_goals", %{"site" => site.domain})
    assert goals |> Enum.filter(& &1.main) |> length() == 2

    assert {:error, "Unknown goals: Nope"} =
             Mcp.call(user, "set_main_goals", %{args | "goals" => ["Nope"]})

    assert names(site) == ["Signup", "Visit /thanks"]
    assert {:ok, _} = Mcp.call(user, "set_main_goals", %{args | "goals" => []})
    assert names(site) == ["Seen", "Signup"]
  end

  test "viewers and strangers cannot set them", %{site: site} do
    viewer = add_guest(site, role: :viewer)

    for user <- [viewer, new_user()] do
      assert {:error, _} =
               Mcp.call(user, "set_main_goals", %{"site" => site.domain, "goals" => ["Signup"]})
    end
  end
end
