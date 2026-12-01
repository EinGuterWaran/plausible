defmodule PlausibleWeb.Plus.Live.SiteLabels do
  @moduledoc """
  Plausible Plus: label filter on the sites page. A row of chips ("All",
  one per label with its number of sites) and a panel to create, rename and
  delete labels and assign sites to them in one grid.
  """
  use PlausibleWeb, :live_component

  import Ecto.Query

  alias PlausiblePlus.SiteLabels

  def update(assigns, socket) do
    socket = assign(socket, assigns)
    socket = assign_new(socket, :managing?, fn -> false end)
    socket = assign_new(socket, :error, fn -> nil end)
    socket = assign_new(socket, :editing, fn -> nil end)
    {:ok, reload(socket)}
  end

  defp reload(socket) do
    team = socket.assigns.team

    sites =
      if team do
        Plausible.Repo.all(
          from(s in Plausible.Site.regular(),
            where: s.team_id == ^team.id,
            order_by: [asc: s.domain],
            select: %{id: s.id, domain: s.domain}
          )
        )
      else
        []
      end

    assign(socket, labels: SiteLabels.list(team), sites: sites)
  end

  # ---------- events ----------

  def handle_event("select", %{"id" => id}, socket) do
    label =
      if id == "", do: nil, else: Enum.find(socket.assigns.labels, &(to_string(&1.id) == id))

    SiteLabels.select(socket.assigns.user, label && label.id)
    send(self(), {:plus_label, label})
    {:noreply, socket}
  end

  def handle_event("toggle-manage", _, socket) do
    {:noreply, assign(socket, managing?: not socket.assigns.managing?, error: nil, editing: nil)}
  end

  def handle_event("create", %{"name" => name}, socket) do
    case SiteLabels.create(socket.assigns.team, name) do
      {:ok, _} -> {:noreply, socket |> assign(error: nil) |> reload()}
      {:error, message} -> {:noreply, assign(socket, error: message)}
    end
  end

  def handle_event("edit", %{"id" => id}, socket) do
    {:noreply, assign(socket, editing: String.to_integer(id), error: nil)}
  end

  def handle_event("rename", %{"label_id" => id, "name" => name}, socket) do
    case SiteLabels.rename(socket.assigns.team, String.to_integer(id), name) do
      :ok -> {:noreply, socket |> assign(editing: nil, error: nil) |> reload() |> notify()}
      {:error, message} -> {:noreply, assign(socket, error: message)}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    :ok = SiteLabels.delete(socket.assigns.team, String.to_integer(id))
    {:noreply, socket |> assign(editing: nil) |> reload() |> notify()}
  end

  def handle_event("toggle-site", %{"label" => label, "site" => site} = params, socket) do
    on? = params["value"] in ["on", "true"]

    SiteLabels.toggle(
      socket.assigns.team,
      String.to_integer(label),
      String.to_integer(site),
      on?
    )

    {:noreply, socket |> reload() |> notify()}
  end

  # tell the sites page when the selected label's sites (or the label itself) changed
  defp notify(socket) do
    case socket.assigns.selected do
      nil ->
        socket

      selected ->
        send(self(), {:plus_label, Enum.find(socket.assigns.labels, &(&1.id == selected.id))})
        socket
    end
  end

  # ---------- view ----------

  def render(assigns) do
    ~H"""
    <div id="plus-site-labels" class={if @team, do: "pt-4", else: "hidden"}>
      <%!-- one scrollable row on phones, wrapping on larger screens --%>
      <div class="flex items-center gap-2 overflow-x-auto sm:overflow-visible sm:flex-wrap -mx-4 px-4 sm:mx-0 sm:px-0 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
        <%= if @labels != [] do %>
          <.chip label="All" count={length(@sites)} active={is_nil(@selected)} id="" myself={@myself} />
          <.chip
            :for={label <- @labels}
            label={label.name}
            count={length(label.site_ids)}
            active={@selected && @selected.id == label.id}
            id={label.id}
            myself={@myself}
          />
        <% end %>
        <button
          type="button"
          phx-click="toggle-manage"
          phx-target={@myself}
          class={[
            @labels == [] && "-ml-3",
            "inline-flex shrink-0 whitespace-nowrap items-center gap-x-1.5 rounded-full px-3 py-1.5 text-sm font-medium text-gray-600 dark:text-gray-400 hover:text-gray-900 dark:hover:text-gray-100 hover:bg-gray-100 dark:hover:bg-gray-800 transition-colors"
          ]}
        >
          <Heroicons.tag class="size-4" />
          {cond do
            @managing? -> "Done"
            @labels == [] -> "Group sites with labels"
            true -> "Edit labels"
          end}
        </button>
      </div>

      <div
        :if={@managing?}
        class="mt-4 bg-white dark:bg-gray-900 rounded-md shadow-sm p-6 flex flex-col gap-y-5"
      >
        <div>
          <h3 class="text-gray-900 dark:text-gray-100 font-medium">Labels</h3>
          <p class="text-sm text-gray-500 dark:text-gray-400 mt-1">
            Group your sites, for example by business. A site can have several labels.
            Click a label above the list to see only its sites.
          </p>
        </div>

        <form phx-submit="create" phx-target={@myself} class="flex items-center gap-3 max-w-md">
          <.input
            name="name"
            value=""
            placeholder="New label, e.g. Directories"
            autocomplete="off"
            mt?={false}
          />
          <.button type="submit" mt?={false}>Add</.button>
        </form>

        <p
          :if={@error}
          class="text-sm rounded-md p-3 bg-red-100 dark:bg-red-900/30 text-gray-900 dark:text-gray-100"
        >
          {@error}
        </p>

        <div
          :if={@labels != []}
          class="overflow-x-auto rounded-md border border-gray-200 dark:border-gray-750"
        >
          <table class="min-w-full text-sm">
            <thead>
              <tr class="bg-gray-50 dark:bg-gray-850">
                <th class="sticky left-0 z-10 bg-gray-50 dark:bg-gray-850 text-left font-medium text-gray-500 dark:text-gray-400 px-4 py-3 min-w-44">
                  Site
                </th>
                <th
                  :for={label <- @labels}
                  class="px-3 py-2 text-left font-medium min-w-32 border-l border-gray-200 dark:border-gray-750"
                >
                  <%= if @editing == label.id do %>
                    <form phx-submit="rename" phx-target={@myself} class="flex items-center gap-1">
                      <input type="hidden" name="label_id" value={label.id} />
                      <input
                        name="name"
                        value={label.name}
                        autofocus
                        class="w-28 rounded-md border border-gray-300 dark:border-gray-700 bg-white dark:bg-gray-800 px-2 py-1 text-sm text-gray-900 dark:text-gray-100"
                      />
                      <button type="submit" class="text-indigo-600 dark:text-indigo-400" title="Save">
                        <Heroicons.check class="size-4" />
                      </button>
                    </form>
                  <% else %>
                    <div class="flex items-center justify-between gap-x-2">
                      <span class="truncate text-gray-900 dark:text-gray-100">{label.name}</span>
                      <span class="flex items-center gap-x-1 shrink-0">
                        <button
                          type="button"
                          phx-click="edit"
                          phx-value-id={label.id}
                          phx-target={@myself}
                          title="Rename"
                          class="text-gray-400 hover:text-gray-700 dark:hover:text-gray-200"
                        >
                          <Heroicons.pencil class="size-3.5" />
                        </button>
                        <button
                          type="button"
                          phx-click="delete"
                          phx-value-id={label.id}
                          phx-target={@myself}
                          data-confirm={"Delete the label \"#{label.name}\"? The sites stay as they are."}
                          title="Delete"
                          class="text-gray-400 hover:text-red-600"
                        >
                          <Heroicons.trash class="size-3.5" />
                        </button>
                      </span>
                    </div>
                  <% end %>
                </th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-200 dark:divide-gray-750">
              <tr :for={site <- @sites} class="group hover:bg-gray-50 dark:hover:bg-gray-850/60">
                <td class="sticky left-0 z-10 bg-white dark:bg-gray-900 group-hover:bg-gray-50 dark:group-hover:bg-gray-850 px-4 py-2">
                  <div class="flex items-center gap-x-2.5 min-w-0">
                    <PlausibleWeb.Live.Sites.favicon domain={site.domain} />
                    <span class="truncate text-gray-900 dark:text-gray-100">{site.domain}</span>
                  </div>
                </td>
                <td
                  :for={label <- @labels}
                  class="px-3 py-2 border-l border-gray-200 dark:border-gray-750"
                >
                  <input
                    type="checkbox"
                    checked={site.id in label.site_ids}
                    phx-click="toggle-site"
                    phx-value-label={label.id}
                    phx-value-site={site.id}
                    phx-target={@myself}
                    aria-label={"#{site.domain} in #{label.name}"}
                    class="size-4 rounded border-gray-300 dark:border-gray-600 text-indigo-600 focus:ring-indigo-500 dark:bg-gray-800 cursor-pointer"
                  />
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </div>
    """
  end

  attr(:label, :string, required: true)
  attr(:count, :integer, required: true)
  attr(:active, :boolean, required: true)
  attr(:id, :any, required: true)
  attr(:myself, :any, required: true)

  defp chip(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="select"
      phx-value-id={@id}
      phx-target={@myself}
      class={[
        "inline-flex shrink-0 whitespace-nowrap items-center gap-x-1.5 rounded-full px-3 py-1.5 text-sm font-medium transition-colors",
        if(@active,
          do: "bg-indigo-600 text-white",
          else:
            "bg-white text-gray-700 shadow-sm hover:bg-gray-50 dark:bg-gray-800 dark:text-gray-200 dark:hover:bg-gray-750"
        )
      ]}
    >
      {@label}
      <span class={[
        "text-xs",
        if(@active, do: "text-indigo-100", else: "text-gray-500 dark:text-gray-400")
      ]}>
        {@count}
      </span>
    </button>
    """
  end
end
