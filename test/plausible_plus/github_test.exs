defmodule PlausiblePlus.GithubTest do
  use Plausible.DataCase
  use Plausible.Teams.Test

  import Mox

  alias PlausiblePlus.Github
  alias PlausiblePlus.Github.{Classifier, Client}

  setup :verify_on_exit!

  @mock Plausible.HTTPClient.Mock

  defp commit(sha, parents, date, message \\ "Change") do
    %{
      "sha" => sha,
      "parents" => Enum.map(parents, &%{"sha" => &1}),
      "author" => %{"type" => "User"},
      "commit" => %{
        "message" => message,
        "author" => %{"name" => "Ada"},
        "committer" => %{"date" => date}
      }
    }
  end

  describe "shipped_at/1" do
    test "commits of a branch ship with the merge" do
      commits = [
        commit("m2", ["m1", "b2"], "2026-12-10T12:00:00Z"),
        commit("b2", ["b1"], "2026-12-05T12:00:00Z"),
        commit("m1", ["m0"], "2026-12-04T12:00:00Z"),
        commit("b1", ["m0"], "2026-12-03T12:00:00Z"),
        commit("m0", ["unknown"], "2026-12-01T12:00:00Z")
      ]

      assert Github.shipped_at(commits) == %{
               "m0" => ~N[2026-12-01 12:00:00],
               "m1" => ~N[2026-12-04 12:00:00],
               "b1" => ~N[2026-12-10 12:00:00],
               "b2" => ~N[2026-12-10 12:00:00],
               "m2" => ~N[2026-12-10 12:00:00]
             }
    end
  end

  describe "sync" do
    test "stores commits with files, and only asks for the head when nothing changed" do
      site = new_site()

      Repo.query!(
        "INSERT INTO plausible_plus.site_repos (site_id, repo, branch) VALUES ($1, 'ada/site', 'main')",
        [site.id]
      )

      stub(@mock, :get, fn "https://api.github.com/repos/ada/site/commits" <> rest, headers ->
        # no token, no authorization header
        refute List.keymember?(headers, "authorization", 0)

        body =
          case rest do
            "?per_page=1&sha=main" -> [%{"sha" => "a1"}]
            "?per_page=100" <> _ -> [commit("a1", [], iso(-1), "feat: New pricing (#3)")]
            "/a1" -> %{"files" => [%{"filename" => "src/app/pricing/page.tsx"}]}
          end

        {:ok, %Finch.Response{status: 200, body: body, headers: []}}
      end)

      Github.sync(site.id)

      assert [%{repo: "ada/site", files: ["src/app/pricing/page.tsx"]} = stored] =
               Github.commits(site, ~N[2020-01-01 00:00:00], ~N[2100-01-01 00:00:00])

      assert %{title: "New pricing", notable: true, pages: ["/pricing"]} =
               Classifier.classify(stored)

      assert [%{error: nil, head_sha: "a1", synced_at: %{}}] = Github.repos(site)

      expect(
        @mock,
        :get,
        1,
        fn "https://api.github.com/repos/ada/site/commits?per_page=1&sha=main", _ ->
          {:ok, %Finch.Response{status: 200, body: [%{"sha" => "a1"}], headers: []}}
        end
      )

      Github.sync(site.id)
    end

    test "a problem is stored for the settings page" do
      site = new_site()

      Repo.query!(
        "INSERT INTO plausible_plus.site_repos (site_id, repo, branch) VALUES ($1, 'ada/gone', 'main')",
        [site.id]
      )

      stub(@mock, :get, fn _, _ ->
        {:error, Plausible.HTTPClient.Non200Error.new(%Finch.Response{status: 404})}
      end)

      Github.sync(site.id)
      assert [%{error: "Repository not found" <> _}] = Github.repos(site)
    end
  end

  describe "connect/2" do
    test "checks the token and stores it encrypted" do
      site = new_site()
      token = "github_pat_" <> String.duplicate("a", 40)

      expect(@mock, :get, fn "https://api.github.com/user", headers ->
        assert {"authorization", "Bearer " <> ^token} = List.keyfind(headers, "authorization", 0)
        {:ok, %Finch.Response{status: 200, body: %{"login" => "ada"}, headers: []}}
      end)

      assert {:ok, "ada"} = Github.connect(site.team_id, " #{token} ")
      assert Github.token(site.team_id) == token

      %{rows: [[raw]]} = Repo.query!("SELECT token FROM plausible_plus.github_connections")
      refute raw =~ token
    end

    test "does not send something else to GitHub" do
      assert {:error, _} = Github.connect(1, "not a token\r\nx: y")
    end
  end

  test "suggests the matching repository" do
    repos = ["x/other", "x/metallhaus-website", "x/klamottenwetter", "x/longer.blue"]
    assert Github.suggest("longer.blue", repos) == "x/longer.blue"
    assert Github.suggest("klamottenwetter.de", repos) == "x/klamottenwetter"
    assert Github.suggest("metallhaus.group", repos) == "x/metallhaus-website"
    assert Github.suggest("indiefounders.de", repos) == nil
  end

  test "valid repository names" do
    assert Client.valid_repo?("EinGuterWaran/boilerplatehub.com")

    for bad <- ["x", "x/y/z", "../user", "x/..", "x/y?z=1", "x/y\n"],
        do: refute(Client.valid_repo?(bad))
  end

  describe "Classifier" do
    test "files to pages" do
      for {file, target} <- [
            {"src/routes/free-tools/twitter/+page.svelte", {:page, "/free-tools/twitter"}},
            {"src/routes/compare/[slug]/_lib/Table.svelte", {:page, "/compare/*"}},
            {"src/routes/+page.svelte", {:page, "/"}},
            {"src/routes/+layout.svelte", :site},
            {"src/routes/blog/+layout.svelte", {:page, "/blog**"}},
            {"src/routes/sitemap.xml/+server.js", :none},
            {"src/routes/admin/users/+page.svelte", :none},
            {"app/(marketing)/pricing/page.tsx", {:page, "/pricing"}},
            {"apps/web/src/app/docs/[...slug]/page.tsx", {:page, "/docs/**"}},
            {"app/[locale]/about/page.tsx", {:page, "**/about"}},
            {"app/api/x/route.ts", :none},
            {"app/layout.tsx", :site},
            {"src/pages/index.astro", {:page, "/"}},
            {"pages/blog/[slug].tsx", {:page, "/blog/*"}},
            {"src/content/blog/my-post.md", {:page, "**/my-post"}},
            {"src/lib/footer.svelte", :site},
            {"README.md", :none},
            {"package-lock.json", :none},
            {".github/workflows/ci.yml", :none},
            {"src/lib/x.test.ts", :none}
          ] do
        assert Classifier.target(file) == target, "#{file}: #{inspect(Classifier.target(file))}"
      end
    end

    test "noise" do
      base = %{merge: false, bot: false, files: ["src/lib/a.js"], message: ""}
      notable? = &Classifier.classify(Map.merge(base, &1)).notable

      assert notable?.(%{message: "Add search"})
      assert notable?.(%{message: "fix: broken links"})
      # looks like a type, is none
      assert notable?.(%{message: "listings: new cover image"})
      refute notable?.(%{message: "chore: bump deps"})
      refute notable?.(%{message: "Bump next from 1 to 2"})
      refute notable?.(%{message: "Add search", merge: true})
      refute notable?.(%{message: "Add search", bot: true})
      refute notable?.(%{message: "Add tests", files: ["test/a.js", "README.md"]})
    end

    test "many pages are a change of the whole site" do
      files = for i <- 1..8, do: "src/routes/p#{i}/+page.svelte"
      assert Classifier.scope(files) == %{scope: :site, pages: []}
    end
  end

  defp iso(days), do: DateTime.utc_now() |> DateTime.add(days, :day) |> DateTime.to_iso8601()
end
