defmodule PlausiblePlus.Github.Client do
  @moduledoc """
  Plausible Plus: the few read-only GitHub API calls behind "What you shipped".
  Works without a token for public repositories (with GitHub's low anonymous rate limit).
  """

  alias Plausible.HTTPClient

  @api "https://api.github.com"
  @max_repo_pages 5
  @max_commit_pages 5

  def valid_repo?(repo) when is_binary(repo),
    do: repo =~ ~r/\A[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+\z/ and not (repo =~ ~r/(\A|\/)\.+(\/|\z)/)

  def valid_repo?(_), do: false

  @doc "Login of the token's owner."
  def login(token) do
    with {:ok, %{"login" => login}} <- get("/user", token), do: {:ok, login}
  end

  @doc "Names of all repositories the token can read, last pushed first."
  def repos(token) do
    with {:ok, repos} <-
           pages(
             "/user/repos?per_page=100&sort=pushed&affiliation=owner,collaborator,organization_member",
             token,
             @max_repo_pages
           ) do
      {:ok, Enum.map(repos, & &1["full_name"])}
    end
  end

  @doc "Canonical name and default branch."
  def repo(name, token) do
    with {:ok, %{"full_name" => full_name, "default_branch" => branch}} <-
           get("/repos/#{name}", token) do
      {:ok, %{name: full_name, branch: branch}}
    end
  end

  @doc "SHA of the newest commit of the branch."
  def head(name, branch, token) do
    case get("/repos/#{name}/commits?per_page=1&sha=#{URI.encode_www_form(branch)}", token) do
      {:ok, [%{"sha" => sha} | _]} -> {:ok, sha}
      {:ok, _} -> {:ok, nil}
      error -> error
    end
  end

  def commits(name, branch, %DateTime{} = since, token) do
    pages(
      "/repos/#{name}/commits?per_page=100&sha=#{URI.encode_www_form(branch)}&since=#{since |> DateTime.truncate(:second) |> DateTime.to_iso8601()}",
      token,
      @max_commit_pages
    )
  end

  @doc "Paths a commit changed (GitHub returns up to 300)."
  def files(name, sha, token) do
    with {:ok, commit} <- get("/repos/#{name}/commits/#{sha}", token) do
      {:ok, Enum.map(commit["files"] || [], & &1["filename"])}
    end
  end

  @doc "Content of one file of the branch, nil when there is none."
  def file(name, branch, path, token) do
    case get("/repos/#{name}/contents/#{path}?ref=#{URI.encode_www_form(branch)}", token) do
      {:ok, %{"content" => content}} -> {:ok, Base.decode64!(content, ignore: :whitespace)}
      {:ok, _} -> {:ok, nil}
      {:error, :not_found} -> {:ok, nil}
      error -> error
    end
  end

  defp pages(path, token, max, page \\ 1) do
    with {:ok, list} when is_list(list) <- get("#{path}&page=#{page}", token) do
      if length(list) == 100 and page < max do
        with {:ok, rest} <- pages(path, token, max, page + 1), do: {:ok, list ++ rest}
      else
        {:ok, list}
      end
    end
  end

  defp get(path, token) do
    headers = [
      {"accept", "application/vnd.github+json"},
      {"user-agent", "plausible-plus"},
      {"x-github-api-version", "2022-11-28"}
    ]

    headers = if token, do: [{"authorization", "Bearer #{token}"} | headers], else: headers

    case HTTPClient.impl().get(@api <> path, headers) do
      {:ok, %{body: body}} -> {:ok, body}
      {:error, %{reason: %{status: status} = response}} -> {:error, reason(status, response)}
      {:error, _} -> {:error, :unreachable}
    end
  end

  defp reason(401, _), do: :bad_token
  # an empty repository
  defp reason(409, _), do: :empty
  defp reason(404, _), do: :not_found

  defp reason(status, response) when status in [403, 429] do
    limited? =
      Enum.any?(response.headers || [], fn {k, v} -> k == "x-ratelimit-remaining" and v == "0" end)

    if limited? or status == 429, do: :rate_limited, else: :not_found
  end

  defp reason(_, _), do: :unreachable

  def message(:bad_token), do: "GitHub no longer accepts the token. Please add a new one."
  def message(:not_found), do: "Repository not found, or the token has no access to it."
  def message(:rate_limited), do: "GitHub's rate limit is reached. Trying again later."
  def message(:empty), do: "The repository has no commits yet."

  def message(:bad_page_map),
    do: "plausible-pages.json could not be read. It has to map file names to lists of pages."

  def message(_), do: "GitHub could not be reached. Trying again later."
end
