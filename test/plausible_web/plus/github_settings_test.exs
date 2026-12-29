defmodule PlausibleWeb.Plus.Live.GithubSettingsTest do
  use PlausibleWeb.ConnCase

  import Mox
  import Phoenix.LiveViewTest

  @mock Plausible.HTTPClient.Mock

  setup [:create_user, :log_in, :create_site, :verify_on_exit!]

  # GitHub with one repository per site
  defp stub_github(repos) do
    stub(@mock, :get, fn "https://api.github.com" <> path, _headers ->
      body =
        case path do
          "/user" -> %{"login" => "ada"}
          "/user/repos" <> _ -> Enum.map(repos, &%{"full_name" => &1})
          "/repos/" <> name -> %{"full_name" => name, "default_branch" => "main"}
        end

      {:ok, %Finch.Response{status: 200, body: body, headers: []}}
    end)

    set_mox_global()
  end

  test "token, suggestion and all other sites", %{conn: conn, user: user} do
    site = new_site(owner: user, domain: "one.example")
    other = new_site(owner: user, domain: "two.example")
    stub_github(["ada/one", "ada/two.example"])

    {:ok, view, html} =
      live_isolated(conn, PlausibleWeb.Plus.Live.GithubSettings,
        session: %{"domain" => site.domain}
      )

    assert html =~ "Create a read-only token"

    view
    |> element("#github-token-form")
    |> render_submit(%{"token" => "github_pat_" <> String.duplicate("a", 30)})

    html = render(view)
    assert html =~ "Team token of ada"
    assert html =~ "ada/one"
    assert html =~ "1 more site with a matching repository"
    # the token itself is never shown again
    refute html =~ "aaaaaaaa"

    render_click(view, "add-repo", %{"repo" => "https://github.com/ada/one"})
    assert [%{repo: "ada/one", branch: "main"}] = PlausiblePlus.Github.repos(site)

    render_click(view, "add-others", %{})
    assert [%{repo: "ada/two.example"}] = PlausiblePlus.Github.repos(other)
  end

  test "editors can neither see repositories nor add one", %{conn: conn, user: user} do
    site = new_site()
    add_guest(site, user: user, role: :editor)

    page = conn |> get("/#{site.domain}/settings/integrations") |> html_response(200)
    assert page =~ "An owner or admin of the team can add one"

    {:ok, view, _} =
      live_isolated(conn, PlausibleWeb.Plus.Live.GithubSettings,
        session: %{"domain" => site.domain}
      )

    render_click(view, "add-repo", %{"repo" => "ada/one"})
    assert PlausiblePlus.Github.repos(site) == []
  end
end
