defmodule PlausiblePlus.Github do
  @moduledoc """
  Plausible Plus: GitHub repositories of a site and their commits.

  A team stores one read-only token (encrypted), every site can have several repositories.
  `PlausiblePlus.Workers.GithubSync` reads new commits every 15 minutes. Only messages,
  authors, dates and the names of changed files are stored, never code. The only file that is
  read is `plausible-pages.json`, which tells what file belongs to which pages.
  """

  require Logger

  alias Plausible.{Repo, Site}
  alias Plausible.Auth.TOTP.Vault
  alias PlausiblePlus.Github.{Classifier, Client}
  alias PlausiblePlus.Workers.GithubSync

  @history_days 120
  @max_repos_per_site 5
  # file lists need one request per commit, the rest follows with the next run
  @max_file_requests 200
  @page_map_file "plausible-pages.json"

  # ---------- token ----------

  def connection(team_id) do
    case Repo.query!(
           "SELECT login FROM plausible_plus.github_connections WHERE team_id = $1",
           [team_id]
         ) do
      %{rows: [[login]]} -> %{login: login}
      _ -> nil
    end
  end

  def token(team_id) do
    with %{rows: [[encrypted]]} <-
           Repo.query!(
             "SELECT token FROM plausible_plus.github_connections WHERE team_id = $1",
             [team_id]
           ),
         {:ok, token} when is_binary(token) <- Vault.decrypt(encrypted) do
      token
    else
      _ -> nil
    end
  end

  @doc "Checks the token with GitHub before it is saved."
  def connect(team_id, token) when is_binary(token) do
    token = String.trim(token)

    with true <- token =~ ~r/\A[A-Za-z0-9_]{20,255}\z/ || {:error, :invalid},
         {:ok, login} <- Client.login(token) do
      Repo.query!(
        """
        INSERT INTO plausible_plus.github_connections (team_id, token, login, updated_at)
        VALUES ($1, $2, $3, now())
        ON CONFLICT (team_id) DO UPDATE
          SET token = EXCLUDED.token, login = EXCLUDED.login, updated_at = now()
        """,
        [team_id, Vault.encrypt!(token), login]
      )

      {:ok, login}
    else
      {:error, :invalid} -> {:error, "This does not look like a GitHub token."}
      {:error, :bad_token} -> {:error, "GitHub does not accept this token."}
      {:error, reason} -> {:error, Client.message(reason)}
    end
  end

  def disconnect(team_id) do
    Repo.query!("DELETE FROM plausible_plus.github_connections WHERE team_id = $1", [team_id])
    :ok
  end

  def available_repos(team_id) do
    case token(team_id) do
      nil -> {:ok, []}
      token -> Client.repos(token)
    end
  end

  # ---------- repositories of a site ----------

  def repos(%Site{id: site_id}) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT id, repo, branch, head_sha, synced_at, error FROM plausible_plus.site_repos
        WHERE site_id = $1 ORDER BY id
        """,
        [site_id]
      )

    Enum.map(rows, fn [id, repo, branch, head_sha, synced_at, error] ->
      %{
        id: id,
        repo: repo,
        branch: branch,
        head_sha: head_sha,
        synced_at: synced_at,
        error: error
      }
    end)
  end

  @doc "Site ids that already have a repository."
  def connected_site_ids(site_ids) do
    %{rows: rows} =
      Repo.query!(
        "SELECT DISTINCT site_id FROM plausible_plus.site_repos WHERE site_id = ANY($1)",
        [site_ids]
      )

    List.flatten(rows)
  end

  def add_repo(%Site{} = site, name) do
    name = clean_name(name)

    with true <- Client.valid_repo?(name) || {:error, "Please enter a repository as owner/name."},
         true <-
           length(repos(site)) < @max_repos_per_site ||
             {:error, "A site can have up to #{@max_repos_per_site} repositories."},
         {:ok, %{name: name, branch: branch}} <- Client.repo(name, token(site.team_id)) do
      Repo.query!(
        """
        INSERT INTO plausible_plus.site_repos (site_id, repo, branch) VALUES ($1, $2, $3)
        ON CONFLICT (site_id, lower(repo)) DO NOTHING
        """,
        [site.id, name, branch]
      )

      %{site_id: site.id} |> GithubSync.new() |> Oban.insert()
      {:ok, name}
    else
      {:error, reason} when is_atom(reason) -> {:error, Client.message(reason)}
      {:error, message} -> {:error, message}
    end
  end

  def remove_repo(%Site{id: site_id}, id) do
    Repo.query!("DELETE FROM plausible_plus.site_repos WHERE site_id = $1 AND id = $2", [
      site_id,
      id
    ])

    :ok
  end

  defp clean_name(name) do
    name
    |> to_string()
    |> String.trim()
    |> String.replace(~r/\A(https?:\/\/)?(www\.)?github\.com\//, "")
    |> String.replace(~r/(\.git)?\/?\z/, "")
  end

  @doc """
  The repository that most likely belongs to a domain: "boilerplatehub.com" matches
  `you/boilerplatehub.com` before `you/boilerplatehub`, then `you/boilerplatehub-website`.
  """
  def suggest(domain, available) do
    full = normalize(domain)
    bare = domain |> String.replace(~r/\.[a-z]+\z/i, "") |> normalize()

    by_name =
      Enum.map(available, fn repo -> {repo, repo |> String.split("/") |> List.last()} end)

    find = fn check ->
      Enum.find_value(by_name, fn {repo, name} -> check.(normalize(name)) && repo end)
    end

    find.(&(&1 == full)) || find.(&(&1 == bare)) ||
      find.(&(&1 in [bare <> "website", bare <> "site", bare <> "web", bare <> "app"]))
  end

  defp normalize(name), do: name |> String.downcase() |> String.replace(~r/[^a-z0-9]/, "")

  # ---------- commits ----------

  @doc "Commits of all repositories of the site, newest first. `from` and `to` are UTC."
  def commits(%Site{id: site_id}, from, to) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT r.repo, c.sha, c.message, c.author, c.bot, c.merge, c.shipped_at, c.files, r.page_map
        FROM plausible_plus.commits c
        JOIN plausible_plus.site_repos r ON r.id = c.site_repo_id
        WHERE r.site_id = $1 AND c.shipped_at >= $2 AND c.shipped_at <= $3
        ORDER BY c.shipped_at DESC, c.sha
        """,
        [site_id, from, to]
      )

    Enum.map(rows, fn [repo, sha, message, author, bot, merge, shipped_at, files, page_map] ->
      %{
        repo: repo,
        sha: sha,
        message: message,
        author: author,
        bot: bot,
        merge: merge,
        shipped_at: shipped_at,
        files: files,
        page_map: page_map
      }
    end)
  end

  @doc "Reads new commits of one site, or of all sites."
  def sync(site_id \\ nil) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT r.id, r.repo, r.branch, r.head_sha, s.team_id
        FROM plausible_plus.site_repos r JOIN public.sites s ON s.id = r.site_id
        WHERE $1::bigint IS NULL OR r.site_id = $1 ORDER BY r.id
        """,
        [site_id]
      )

    Enum.each(rows, fn [id, repo, branch, head_sha, team_id] ->
      sync_repo(%{id: id, repo: repo, branch: branch, head_sha: head_sha}, token(team_id))
    end)
  end

  defp sync_repo(row, token) do
    result =
      with {:ok, branch} <- branch(row, token),
           {:ok, head} <- Client.head(row.repo, branch, token) do
        if head != row.head_sha or pending_files?(row.id),
          do: import_commits(row, branch, head, token),
          else: :ok
      end

    case result do
      :ok -> finish(row.id, nil)
      {:error, :empty} -> finish(row.id, nil)
      {:error, reason} -> finish(row.id, Client.message(reason))
    end
  rescue
    error ->
      Logger.error("[Plausible Plus] GitHub sync of #{row.repo} failed: #{inspect(error)}")
      finish(row.id, "The last sync failed. Trying again later.")
  end

  defp branch(%{branch: branch}, _) when is_binary(branch) and branch != "", do: {:ok, branch}

  defp branch(row, token) do
    with {:ok, %{branch: branch}} <- Client.repo(row.repo, token) do
      Repo.query!("UPDATE plausible_plus.site_repos SET branch = $2 WHERE id = $1", [
        row.id,
        branch
      ])

      {:ok, branch}
    end
  end

  defp finish(id, error) do
    Repo.query!(
      "UPDATE plausible_plus.site_repos SET synced_at = now(), error = $2 WHERE id = $1",
      [id, error]
    )
  end

  defp pending_files?(id) do
    %{rows: [[pending?]]} =
      Repo.query!(
        """
        SELECT EXISTS (SELECT 1 FROM plausible_plus.commits
                       WHERE site_repo_id = $1 AND files IS NULL AND NOT merge)
        """,
        [id]
      )

    pending?
  end

  defp import_commits(row, branch, head, token) do
    since = DateTime.add(DateTime.utc_now(), -@history_days, :day)

    with {:ok, commits} <- Client.commits(row.repo, branch, since, token) do
      shipped = shipped_at(commits)

      Enum.each(commits, fn commit ->
        Repo.query!(
          """
          INSERT INTO plausible_plus.commits
            (site_repo_id, sha, message, author, bot, merge, shipped_at)
          VALUES ($1, $2, $3, $4, $5, $6, $7)
          ON CONFLICT (site_repo_id, sha) DO UPDATE SET shipped_at = EXCLUDED.shipped_at
          """,
          [
            row.id,
            commit["sha"],
            commit |> get_in(["commit", "message"]) |> to_string() |> String.slice(0, 2000),
            get_in(commit, ["commit", "author", "name"]),
            bot?(commit),
            length(commit["parents"] || []) > 1,
            shipped[commit["sha"]]
          ]
        )
      end)

      # commits that a force push removed from the branch
      if commits != [] do
        Repo.query!(
          """
          DELETE FROM plausible_plus.commits
          WHERE site_repo_id = $1 AND shipped_at >= $2 AND NOT (sha = ANY($3))
          """,
          [row.id, shipped |> Map.values() |> Enum.min(NaiveDateTime), Map.keys(shipped)]
        )
      end

      with :ok <- import_files(row, token),
           :ok <- import_page_map(row, branch, token) do
        Repo.query!("UPDATE plausible_plus.site_repos SET head_sha = $2 WHERE id = $1", [
          row.id,
          head
        ])

        :ok
      end
    end
  end

  # A broken file is reported in the settings until it is fixed, the last good one stays in use.
  defp import_page_map(row, branch, token) do
    with {:ok, content} <- Client.file(row.repo, branch, @page_map_file, token) do
      case if(content, do: Classifier.page_map(content), else: {:ok, nil}) do
        {:ok, map} ->
          Repo.query!("UPDATE plausible_plus.site_repos SET page_map = $2 WHERE id = $1", [
            row.id,
            map
          ])

          :ok

        :error ->
          {:error, :bad_page_map}
      end
    end
  end

  defp import_files(row, token) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT sha FROM plausible_plus.commits
        WHERE site_repo_id = $1 AND files IS NULL AND NOT merge
        ORDER BY shipped_at DESC LIMIT $2
        """,
        [row.id, @max_file_requests]
      )

    Enum.reduce_while(rows, :ok, fn [sha], :ok ->
      case Client.files(row.repo, sha, token) do
        {:ok, files} ->
          Repo.query!(
            "UPDATE plausible_plus.commits SET files = $3 WHERE site_repo_id = $1 AND sha = $2",
            [row.id, sha, files]
          )

          {:cont, :ok}

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
  end

  defp bot?(commit) do
    get_in(commit, ["author", "type"]) == "Bot" or
      String.ends_with?(to_string(get_in(commit, ["commit", "author", "name"])), "[bot]")
  end

  @doc """
  When each commit reached the branch: `%{sha => NaiveDateTime}`.

  A commit on a feature branch goes live when the branch is merged, not when it was written.
  So everything that came in with a merge gets the date of that merge. `commits` is GitHub's
  list, newest first.
  """
  def shipped_at([]), do: %{}

  def shipped_at([head | _] = commits) do
    by_sha = Map.new(commits, &{&1["sha"], &1})

    head["sha"]
    |> main_line(by_sha, [])
    # oldest first, so a commit belongs to the first merge that contains it
    |> Enum.reduce(%{}, fn sha, acc ->
      commit = by_sha[sha]
      date = committed_at(commit)
      merged = commit |> parents() |> Enum.drop(1)
      merged |> mark(by_sha, date, acc) |> Map.put(sha, date)
    end)
    |> then(fn acc ->
      Enum.reduce(commits, acc, &Map.put_new(&2, &1["sha"], committed_at(&1)))
    end)
  end

  defp main_line(sha, by_sha, acc) do
    case by_sha[sha] do
      nil -> acc
      commit -> commit |> parents() |> List.first() |> main_line(by_sha, [sha | acc])
    end
  end

  defp mark([], _by_sha, _date, acc), do: acc

  defp mark([sha | rest], by_sha, date, acc) do
    if Map.has_key?(acc, sha) or not Map.has_key?(by_sha, sha) do
      mark(rest, by_sha, date, acc)
    else
      mark(parents(by_sha[sha]) ++ rest, by_sha, date, Map.put(acc, sha, date))
    end
  end

  defp parents(commit), do: Enum.map(commit["parents"] || [], & &1["sha"])

  defp committed_at(commit) do
    {:ok, date, _} = commit |> get_in(["commit", "committer", "date"]) |> DateTime.from_iso8601()
    DateTime.to_naive(date)
  end
end
