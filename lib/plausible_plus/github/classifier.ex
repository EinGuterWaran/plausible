defmodule PlausiblePlus.Github.Classifier do
  @moduledoc """
  Plausible Plus: decides what a commit means for visitors.

    * is it noise (merges, bots, tests, CI, docs, dependencies, formatting)?
    * which pages does it change, or does it touch the whole site?

  Pages come from the file names. Known are the routes of Next.js (app and pages router),
  SvelteKit, Astro and Nuxt, and content files such as `content/blog/my-post.md`, which match
  every page that ends in `/my-post`. Dynamic route segments become wildcards as in goals.

  Other projects, e.g. with own scripts that generate the pages, can put a
  `plausible-pages.json` into the root of the repository, see `target/2`. It wins over the rules.
  """

  @quiet_types ~w(chore ci test tests docs doc style build refactor wip)
  @quiet_words ~r/\A(bump|lint|format|prettier|typo|wip|merge|update (dependencies|deps|lockfile|readme)|revert "?merge)\b/i

  # files that visitors never notice
  @quiet_files [
    ~r/\A\.(github|vscode|claude|cursor|husky)\//,
    ~r/(\A|\/)\.[a-z]+(rc|ignore|config)?[^\/]*\z/i,
    ~r/(\A|\/)(__tests__|__mocks__|tests?|e2e|spec|docs?|scripts?|migrations?|fixtures|supabase|drizzle|prisma)\//,
    ~r/(\A|\/)(readme|changelog|license|claude|agents|contributing|security)[^\/]*\z/i,
    ~r/(\A|\/)(package-lock\.json|yarn\.lock|pnpm-lock\.yaml|bun\.lockb?|composer\.lock|gemfile\.lock|poetry\.lock|uv\.lock)\z/i,
    ~r/(\A|\/)(dockerfile|docker-compose[^\/]*|makefile|tsconfig[^\/]*|eslint[^\/]*|vitest[^\/]*|jest[^\/]*|playwright[^\/]*)\z/i,
    ~r/\A[^\/]+\.(md|txt|toml|ya?ml)\z/i
  ]

  @test_file ~r/\.(test|spec|stories)\.[a-z]+\z/

  @page_extensions ~r/\.(astro|vue|svelte|tsx?|jsx?|mdx?|html)\z/
  # "scripts/baby.ts": ["/baby/**"]
  @max_map_entries 200
  # more pages than this is a change of the whole site
  @max_pages 6

  @doc """
  Returns `%{title, notable, scope, pages}`. `scope` is `:pages`, `:site` or `:none`,
  `pages` are paths with wildcards, e.g. `["/pricing", "/blog/*"]`.
  """
  def classify(commit) do
    {type, title} = title(commit.message)
    %{scope: scope, pages: pages} = scope(commit.files, commit[:page_map])

    quiet? =
      commit.merge or commit.bot or type in @quiet_types or title =~ @quiet_words or
        scope == :none

    %{title: title, type: type, notable: not quiet?, scope: scope, pages: pages}
  end

  @doc ~S|"feat(blog): add search (#12)" becomes `{"feat", "Add search"}`.|
  def title(message) do
    line = message |> String.split("\n", parts: 2) |> hd() |> String.trim()

    {type, text} =
      case Regex.run(~r/\A([a-z]+)(\([^)]*\))?!?:\s+(.+)\z/i, line) do
        [_, type, _, text] -> known_type(String.downcase(type), text, line)
        _ -> {nil, line}
      end

    {type, text |> String.replace(~r/\s*\(#\d+\)\z/, "") |> capitalize()}
  end

  @types ~w(feat feature fix perf seo content copy ui ux design hotfix) ++ @quiet_types
  defp known_type(type, text, _line) when type in @types, do: {type, text}
  defp known_type(_, _, line), do: {nil, line}

  defp capitalize(""), do: ""

  defp capitalize(text) do
    {first, rest} = String.split_at(text, 1)
    String.upcase(first) <> rest
  end

  # files not read yet: assume the whole site
  def scope(files, page_map \\ nil)
  def scope(nil, _), do: %{scope: :site, pages: []}
  def scope([], _), do: %{scope: :none, pages: []}

  def scope(files, page_map) do
    targets = Enum.map(files, &target(&1, page_map))
    # files of one entry in the page map belong together, however many pages it lists
    groups = targets |> Enum.map(&pages/1) |> Enum.reject(&(&1 == [])) |> Enum.uniq()
    pages = groups |> List.flatten() |> Enum.uniq() |> Enum.sort()

    cond do
      Enum.all?(targets, &(&1 == :none)) -> %{scope: :none, pages: []}
      pages == [] or length(pages) > @max_pages -> %{scope: :site, pages: []}
      # a shared component next to one or two pages: most likely made for those pages
      Enum.any?(targets, &(&1 == :site)) and length(groups) > 2 -> %{scope: :site, pages: []}
      true -> %{scope: :pages, pages: pages}
    end
  end

  defp pages({:page, path}), do: [path]
  defp pages({:pages, paths}), do: paths
  defp pages(_), do: []

  @doc """
  Checks the content of a `plausible-pages.json`: `{:ok, map}` or `:error`.

  Keys are file names with `*` and `**`. Values are a list of pages (wildcards as in goals),
  `"site"` for the whole site, or `[]` for files that visitors never notice.
  """
  def page_map(json) do
    with {:ok, %{} = map} when map_size(map) <= @max_map_entries <- Jason.decode(json),
         true <- Enum.all?(map, fn {_, value} -> valid_pages?(value) end) do
      {:ok, map}
    else
      _ -> :error
    end
  end

  defp valid_pages?("site"), do: true

  defp valid_pages?(pages) when is_list(pages),
    do: length(pages) <= @max_pages and Enum.all?(pages, &(is_binary(&1) and &1 =~ ~r/\A[\/*]/))

  defp valid_pages?(_), do: false

  @doc "Like `target/1`, but an entry of the page map wins. The longest matching one counts."
  def target(file, page_map) do
    (page_map || %{})
    |> Enum.filter(fn {pattern, _} -> file == pattern or file =~ file_regex(pattern) end)
    |> Enum.max_by(fn {pattern, _} -> {pattern == file, String.length(pattern)} end, fn -> nil end)
    |> case do
      nil -> target(file)
      {_, "site"} -> :site
      {_, []} -> :none
      {_, pages} -> {:pages, pages}
    end
  end

  defp file_regex(pattern) do
    pattern
    |> Regex.escape()
    |> String.replace("\\*\\*", ".*")
    |> String.replace("\\*", "[^/]*")
    |> then(&Regex.compile!("\\A#{&1}\\z"))
  end

  @doc "What one file affects: `:none`, `:site` or `{:page, path}`."
  def target(file) do
    content? = file =~ ~r/(\A|\/)(content|posts|blog|articles)\/.+\.(md|mdx|json|ya?ml)\z/

    cond do
      content? -> content_page(file)
      file =~ @test_file -> :none
      # routes before quiet folders, "/docs" can be a page
      route = after_dir(file, "src/routes") -> sveltekit(route)
      route = after_dir(file, "app") -> next_app(route)
      route = after_dir(file, "pages") -> pages_dir(route)
      Enum.any?(@quiet_files, &(file =~ &1)) -> :none
      true -> :site
    end
  end

  defp content_page(file) do
    slug = file |> Path.basename() |> Path.rootname()
    slug = if slug in ["index", "page"], do: file |> Path.dirname() |> Path.basename(), else: slug
    # "my-post.en.md", "2026-12-01-my-post.md"
    slug =
      slug |> String.replace(~r/\.[a-z]{2}\z/, "") |> String.replace(~r/\A\d{4}-\d\d-\d\d-/, "")

    if slug =~ ~r/\A[\w-]+\z/, do: {:page, "**/#{slug}"}, else: :site
  end

  # "apps/web/src/app/pricing/page.tsx" with "app" gives "pricing/page.tsx"
  defp after_dir(file, dir) do
    case Regex.run(
           ~r/\A(?:(?:apps|packages)\/[^\/]+\/)?(?:src\/)?#{String.replace_prefix(dir, "src/", "")}\/(.+)\z/,
           file
         ) do
      [_, rest] -> rest
      _ -> nil
    end
  end

  defp sveltekit(route) do
    segments = String.split(route, "/")
    name = List.last(segments)
    dirs = Enum.drop(segments, -1)

    cond do
      # an endpoint, e.g. an API or the sitemap
      String.starts_with?(name, "+server") -> :none
      String.starts_with?(name, ["+layout", "+error"]) -> layout(dirs)
      true -> route_page(dirs)
    end
  end

  defp next_app(route) do
    segments = String.split(route, "/")
    name = segments |> List.last() |> Path.rootname()
    dirs = Enum.drop(segments, -1)

    cond do
      name == "route" -> :none
      name in ["layout", "template", "globals", "error", "not-found", "loading"] -> layout(dirs)
      true -> route_page(dirs)
    end
  end

  defp pages_dir(route) do
    segments = route |> String.replace(@page_extensions, "") |> String.split("/")

    cond do
      not (route =~ @page_extensions) -> :site
      String.starts_with?(List.last(segments), "_") -> :site
      List.last(segments) == "index" -> route_page(Enum.drop(segments, -1))
      true -> route_page(segments)
    end
  end

  defp layout(dirs) do
    case route_page(dirs) do
      {:page, "/"} -> :site
      {:page, path} -> {:page, path <> "**"}
      other -> other
    end
  end

  # areas without visitors that count
  @private ~w(api admin dashboard internal)

  defp route_page(dirs) do
    # files next to a page belong to that page: "compare/[slug]/_lib/Table.svelte"
    dirs =
      dirs
      |> Enum.take_while(&(not String.starts_with?(&1, "_") and &1 not in ~w(components lib)))
      |> Enum.reject(&(&1 =~ ~r/\A(\(.*\)|@.*)\z/))

    {locale?, dirs} =
      case dirs do
        [first | rest] when first in ["[locale]", "[lang]", "[[locale]]", "[[lang]]"] ->
          {true, rest}

        _ ->
          {false, dirs}
      end

    case dirs do
      [first | _] when first in @private -> :none
      [] -> {:page, "/"}
      _ -> {:page, if(locale?, do: "**/", else: "/") <> Enum.map_join(dirs, "/", &wildcard/1)}
    end
  end

  defp wildcard(segment) do
    cond do
      segment =~ ~r/\A\[+\.\.\./ -> "**"
      segment =~ ~r/\[.+\]/ -> String.replace(segment, ~r/\[+[^\]]+\]+/, "*")
      true -> segment
    end
  end
end
