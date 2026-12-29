defmodule PlausibleWeb.Plus.Live.GithubSettings do
  @moduledoc """
  Plausible Plus: connect GitHub repositories to a site (Site settings → Integrations).

  The token belongs to the team, so it is entered once. After that every site only needs a
  repository, and the most likely one is suggested. Only owners and admins of the team can
  use this, because the token can list private repositories.
  """
  use PlausibleWeb, :live_view

  alias PlausiblePlus.Github

  @token_url "https://github.com/settings/personal-access-tokens/new?name=Plausible&description=Read-only+access+to+commits+for+Plausible&expires_in=365&contents=read"

  def mount(_params, %{"domain" => domain}, socket) do
    socket =
      assign_new(socket, :site, fn %{current_user: user} ->
        Plausible.Sites.get_for_user!(user, domain,
          roles: [:owner, :admin, :editor, :super_admin]
        )
      end)

    site = socket.assigns.site

    allowed? =
      match?(
        %Plausible.Site{},
        Plausible.Sites.get_for_user(socket.assigns.current_user, domain,
          roles: [:owner, :admin, :super_admin]
        )
      )

    if connected?(socket) and allowed?, do: send(self(), :load_repos)

    {:ok,
     assign(socket,
       allowed?: allowed?,
       connection: Github.connection(site.team_id),
       repos: Github.repos(site),
       available: nil,
       others: [],
       editing_token?: false,
       token_error: nil,
       repo_error: nil,
       token_url: @token_url
     )}
  end

  def handle_info(:load_repos, socket) do
    socket =
      case socket.assigns.connection && Github.available_repos(socket.assigns.site.team_id) do
        nil ->
          assign(socket, available: [])

        {:ok, available} ->
          socket |> assign(available: available, token_error: nil) |> suggest_others()

        {:error, reason} ->
          assign(socket, available: [], token_error: PlausiblePlus.Github.Client.message(reason))
      end

    {:noreply, socket}
  end

  # the first sync runs in the background
  def handle_info(:refresh, socket) do
    socket = assign(socket, repos: Github.repos(socket.assigns.site))
    {:noreply, poll(socket)}
  end

  # nothing below is available to editors, whatever a client sends
  def handle_event(_event, _params, %{assigns: %{allowed?: false}} = socket),
    do: {:noreply, socket}

  def handle_event("save-token", %{"token" => token}, socket) do
    case Github.connect(socket.assigns.site.team_id, token) do
      {:ok, _login} ->
        send(self(), :load_repos)

        {:noreply,
         assign(socket,
           connection: Github.connection(socket.assigns.site.team_id),
           editing_token?: false,
           token_error: nil,
           available: nil
         )}

      {:error, message} ->
        {:noreply, assign(socket, token_error: message)}
    end
  end

  def handle_event("edit-token", _, socket), do: {:noreply, assign(socket, editing_token?: true)}

  def handle_event("cancel-token", _, socket),
    do: {:noreply, assign(socket, editing_token?: false, token_error: nil)}

  def handle_event("remove-token", _, socket) do
    :ok = Github.disconnect(socket.assigns.site.team_id)

    {:noreply, assign(socket, connection: nil, available: [], others: [], editing_token?: false)}
  end

  def handle_event("add-repo", %{"repo" => repo}, socket) do
    case Github.add_repo(socket.assigns.site, repo) do
      {:ok, _} ->
        {:noreply,
         socket |> assign(repo_error: nil, repos: Github.repos(socket.assigns.site)) |> poll()}

      {:error, message} ->
        {:noreply, assign(socket, repo_error: message)}
    end
  end

  def handle_event("remove-repo", %{"id" => id}, socket) do
    with {id, ""} <- Integer.parse(id), do: Github.remove_repo(socket.assigns.site, id)
    {:noreply, assign(socket, repos: Github.repos(socket.assigns.site))}
  end

  def handle_event("add-others", _, socket) do
    failed =
      Enum.filter(socket.assigns.others, fn %{site: site, repo: repo} ->
        not match?({:ok, _}, Github.add_repo(site, repo))
      end)

    connected = length(socket.assigns.others) - length(failed)

    {:noreply,
     socket
     |> assign(others: failed)
     |> put_flash(:success, "Connected #{connected} more #{plural(connected, "site")}.")}
  end

  defp poll(socket) do
    if Enum.any?(socket.assigns.repos, &is_nil(&1.synced_at)),
      do: Process.send_after(self(), :refresh, 3000)

    socket
  end

  # other sites of the team without a repository, where one matches the domain
  defp suggest_others(socket) do
    import Ecto.Query
    %{site: site, available: available} = socket.assigns

    sites =
      Plausible.Repo.all(
        from(s in Plausible.Site.regular(),
          where: s.team_id == ^site.team_id and s.id != ^site.id,
          order_by: s.domain
        )
      )

    connected = Github.connected_site_ids(Enum.map(sites, & &1.id))

    others =
      for other <- sites,
          other.id not in connected,
          repo = Github.suggest(other.domain, available),
          do: %{site: other, repo: repo}

    assign(socket, others: others)
  end

  def render(assigns) do
    assigns =
      assign(assigns,
        suggestion:
          assigns.repos == [] && assigns.available &&
            Github.suggest(assigns.site.domain, assigns.available),
        form?: is_nil(assigns.connection) or assigns.editing_token?
      )

    ~H"""
    <section id="github-settings-main">
      <.flash_messages flash={@flash} />
      <.tile>
        <:title>
          <a id="github">GitHub</a>
        </:title>
        <:subtitle>
          See what you shipped next to your stats, and whether it moved the numbers. Plausible reads commit messages and the names of changed files, never your code.
        </:subtitle>

        <p :if={not @allowed?} class="text-sm text-gray-500 dark:text-gray-400">
          {if @repos == [],
            do: "No repository connected. An owner or admin of the team can add one.",
            else: "Connected: #{Enum.map_join(@repos, ", ", & &1.repo)}"}
        </p>

        <div :if={@allowed?} class="flex flex-col gap-y-6 text-sm">
          <ul
            :if={@repos != []}
            class="divide-y divide-gray-200 dark:divide-gray-700 border border-gray-200 dark:border-gray-700 rounded-md"
          >
            <li :for={repo <- @repos} class="flex items-center justify-between gap-x-4 px-4 py-3">
              <div class="min-w-0">
                <a
                  href={"https://github.com/#{repo.repo}"}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="font-medium text-gray-900 dark:text-gray-100 hover:text-indigo-600 dark:hover:text-indigo-400"
                >
                  {repo.repo}
                </a>
                <p class={[
                  "mt-0.5",
                  if(repo.error,
                    do: "text-red-600 dark:text-red-400",
                    else: "text-gray-500 dark:text-gray-400"
                  )
                ]}>
                  {status(repo)}
                </p>
              </div>
              <button
                type="button"
                phx-click="remove-repo"
                phx-value-id={repo.id}
                data-confirm={"Remove #{repo.repo} from #{@site.domain}?"}
                class="shrink-0 font-medium text-gray-500 hover:text-red-600 dark:text-gray-400 dark:hover:text-red-400"
              >
                Remove
              </button>
            </li>
          </ul>

          <div
            :if={@suggestion}
            class="flex flex-wrap items-center justify-between gap-3 rounded-md bg-indigo-50 dark:bg-indigo-500/10 px-4 py-3"
          >
            <p class="text-gray-900 dark:text-gray-100">
              Looks like <span class="font-medium">{@suggestion}</span> belongs to this site.
            </p>
            <.button phx-click="add-repo" phx-value-repo={@suggestion} mt?={false}>Connect</.button>
          </div>

          <form
            :if={@connection || @repos != []}
            id="github-repo-form"
            phx-submit="add-repo"
            class="flex flex-col gap-y-2 max-w-xl"
          >
            <label for="github-repo" class="font-medium text-gray-900 dark:text-gray-100">
              {if @repos == [], do: "Repository", else: "Add another repository"}
            </label>
            <div class="flex items-center gap-2">
              <input
                id="github-repo"
                name="repo"
                list="github-repos"
                autocomplete="off"
                required
                placeholder={
                  if @available == nil,
                    do: "Loading your repositories…",
                    else: "Search or type owner/name"
                }
                class="flex-1 min-w-0 text-sm text-gray-900 dark:text-white dark:bg-gray-750 block px-3.5 py-2.5 border-gray-300 dark:border-gray-800 focus:outline-none focus:ring-3 focus:ring-indigo-500/20 focus:border-indigo-500 rounded-md"
              />
              <datalist id="github-repos">
                <option :for={repo <- @available || []} value={repo} />
              </datalist>
              <.button type="submit" theme="secondary" mt?={false}>Connect</.button>
            </div>
          </form>
          <p :if={@repo_error} role="alert" class="text-red-600 dark:text-red-400">{@repo_error}</p>

          <div
            :if={@others != []}
            id="github-others"
            class="rounded-md border border-gray-200 dark:border-gray-700 px-4 py-3"
          >
            <div class="flex flex-wrap items-center justify-between gap-3">
              <p class="font-medium text-gray-900 dark:text-gray-100">
                {length(@others)} more {plural(length(@others), "site")} with a matching repository
              </p>
              <.button phx-click="add-others" theme="secondary" mt?={false}>Connect all</.button>
            </div>
            <ul class="mt-2 flex flex-col gap-y-1 text-gray-500 dark:text-gray-400">
              <li :for={other <- @others}>
                <span class="text-gray-900 dark:text-gray-100">{other.site.domain}</span>
                · {other.repo}
              </li>
            </ul>
          </div>

          <form
            :if={@form?}
            id="github-token-form"
            phx-submit="save-token"
            class="flex flex-col gap-y-3 max-w-xl"
          >
            <label for="github-token" class="font-medium text-gray-900 dark:text-gray-100">
              GitHub token for your team
            </label>
            <p class="text-gray-500 dark:text-gray-400">
              <.styled_link href={@token_url} new_tab={true}>Create a read-only token</.styled_link>
              and choose "All repositories" there. You need it once, for all sites of the team. It is stored encrypted.
            </p>
            <div class="flex items-center gap-2">
              <input
                id="github-token"
                type="password"
                name="token"
                autocomplete="off"
                required
                placeholder="github_pat_…"
                class="flex-1 min-w-0 text-sm text-gray-900 dark:text-white dark:bg-gray-750 block px-3.5 py-2.5 border-gray-300 dark:border-gray-800 focus:outline-none focus:ring-3 focus:ring-indigo-500/20 focus:border-indigo-500 rounded-md"
              />
              <.button type="submit" mt?={false}>Save</.button>
              <.button
                :if={@editing_token?}
                type="button"
                theme="secondary"
                phx-click="cancel-token"
                mt?={false}
              >
                Cancel
              </.button>
            </div>
          </form>
          <p :if={@token_error} role="alert" class="text-red-600 dark:text-red-400">
            {@token_error}
          </p>

          <p :if={not @form?} class="text-gray-500 dark:text-gray-400">
            Team token of {@connection.login}.
            <button
              type="button"
              phx-click="edit-token"
              class="font-medium text-indigo-600 dark:text-indigo-400"
            >
              Replace
            </button>
            ·
            <button
              type="button"
              phx-click="remove-token"
              data-confirm="Remove the GitHub token? Private repositories of all sites stop updating."
              class="font-medium text-gray-500 hover:text-red-600 dark:text-gray-400 dark:hover:text-red-400"
            >
              Remove
            </button>
          </p>
        </div>
      </.tile>
    </section>
    """
  end

  defp status(%{error: error}) when is_binary(error), do: error
  defp status(%{synced_at: nil}), do: "Reading the last 120 days of commits…"
  defp status(%{branch: branch}), do: "Branch #{branch}, checked every 15 minutes"

  defp plural(1, word), do: word
  defp plural(_, word), do: word <> "s"
end
