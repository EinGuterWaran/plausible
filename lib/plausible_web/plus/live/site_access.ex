defmodule PlausibleWeb.Plus.Live.SiteAccess do
  @moduledoc """
  Plausible Plus: "Site access" in the team settings. One matrix of sites
  (rows) and people (columns) to decide who sees which site, instead of
  opening every site's settings. Built from Plausible's own components.
  """
  use PlausibleWeb, :live_view

  alias PlausibleWeb.Components.PrimaDropdown
  alias PlausiblePlus.SiteAccess

  def mount(_params, %{"team_id" => team_id}, socket) do
    team = Plausible.Repo.get!(Plausible.Teams.Team, team_id)

    {:ok,
     socket
     |> assign(team: team, search: "", adding?: false, add_form: blank_add_form())
     |> load()}
  end

  defp load(socket) do
    %{sites: sites, people: people} = SiteAccess.load(socket.assigns.team)
    assign(socket, sites: sites, people: people)
  end

  defp blank_add_form, do: %{"email" => "", "role" => "viewer", "sites" => []}

  # ---------- events ----------

  def handle_event("search", %{"search" => search}, socket) do
    {:noreply, assign(socket, search: search)}
  end

  def handle_event("set", %{"person" => person, "site" => site, "role" => role}, socket) do
    socket
    |> run(fn team, user ->
      SiteAccess.set(team, user, person, String.to_integer(site), role(role))
    end)
  end

  def handle_event("set-all", %{"person" => person, "role" => role}, socket) do
    socket
    |> run(fn team, user -> SiteAccess.set_all(team, user, person, role(role)) end,
      success: "Access updated for all sites"
    )
  end

  def handle_event("limit", %{"membership" => id}, socket) do
    socket
    |> run(
      fn team, user -> SiteAccess.limit_member(team, user, String.to_integer(id)) end,
      success: "Access can now be set per site. Remove the sites this person should not see."
    )
  end

  def handle_event("make-member", %{"membership" => id}, socket) do
    socket
    |> run(fn team, _user -> SiteAccess.make_member(team, String.to_integer(id)) end,
      success: "This person is now a team member and sees every site"
    )
  end

  def handle_event("toggle-add", _, socket) do
    {:noreply, assign(socket, adding?: not socket.assigns.adding?, add_form: blank_add_form())}
  end

  def handle_event("add-change", params, socket) do
    {:noreply, assign(socket, add_form: add_params(params))}
  end

  def handle_event("add-select-all", %{"all" => all}, socket) do
    ids = if all == "true", do: Enum.map(socket.assigns.sites, &to_string(&1.id)), else: []
    {:noreply, assign(socket, add_form: Map.put(socket.assigns.add_form, "sites", ids))}
  end

  def handle_event("add-submit", params, socket) do
    form = add_params(params)
    site_ids = Enum.map(form["sites"], &String.to_integer/1)

    case SiteAccess.add_person(
           socket.assigns.team,
           socket.assigns.current_user,
           form["email"],
           role(form["role"]),
           site_ids
         ) do
      {:ok, result} ->
        message =
          case result do
            :granted -> "#{form["email"]} now has access to #{plural(length(site_ids))}"
            :invited -> "Invitation sent to #{form["email"]} for #{plural(length(site_ids))}"
          end

        {:noreply,
         socket
         |> put_live_flash(:success, message)
         |> assign(adding?: false, add_form: blank_add_form())
         |> load()}

      {:error, message} ->
        {:noreply, socket |> assign(add_form: form) |> put_live_flash(:error, message)}
    end
  end

  defp add_params(params) do
    %{
      "email" => params["email"] || "",
      "role" => params["role"] || "viewer",
      "sites" => params["sites"] || []
    }
  end

  defp run(socket, fun, opts \\ []) do
    result = fun.(socket.assigns.team, socket.assigns.current_user)

    socket =
      case result do
        :ok -> put_live_flash(socket, :success, Keyword.get(opts, :success, "Access updated"))
        {:error, message} -> put_live_flash(socket, :error, message)
      end

    {:noreply, load(socket)}
  end

  defp role("viewer"), do: :viewer
  defp role("editor"), do: :editor
  defp role(_), do: :none

  defp plural(1), do: "1 site"
  defp plural(n), do: "#{n} sites"

  # ---------- view ----------

  def render(assigns) do
    assigns =
      assign(assigns,
        visible_sites: filter_sites(assigns.sites, assigns.search),
        limited?: Enum.any?(assigns.people, &(&1.kind != :member))
      )

    ~H"""
    <section id="site-access">
      <.flash_messages flash={@flash} />

      <.tile>
        <:title>
          <a id="site-access">Site access</a>
        </:title>
        <:subtitle>
          Decide who sees which site. Team members see every site. Guests only see the sites you give them.
        </:subtitle>

        <div class="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <form phx-change="search" onsubmit="return false;" class="sm:w-72">
            <.input
              type="text"
              name="search"
              value={@search}
              placeholder="Filter sites"
              autocomplete="off"
              phx-debounce="150"
              mt?={false}
            />
          </form>
          <.button :if={not @adding?} phx-click="toggle-add" mt?={false}>
            <Heroicons.plus class="size-4" /> Add person
          </.button>
        </div>

        <.add_person_form :if={@adding?} sites={@sites} form={@add_form} />

        <div class="mt-6 overflow-x-auto rounded-md border border-gray-200 dark:border-gray-750">
          <table class="min-w-full text-sm">
            <thead>
              <tr class="bg-gray-50 dark:bg-gray-850">
                <th class="sticky left-0 z-10 bg-gray-50 dark:bg-gray-850 text-left font-medium text-gray-500 dark:text-gray-400 px-4 py-3 min-w-44 align-bottom">
                  Site
                </th>
                <th
                  :for={person <- @people}
                  class="px-3 py-3 text-left align-bottom min-w-36 w-36 max-w-40 border-l border-gray-200 dark:border-gray-750"
                >
                  <.person_header person={person} current_user={@current_user} />
                </th>
              </tr>
            </thead>
            <tbody class="divide-y divide-gray-200 dark:divide-gray-750">
              <tr
                :for={site <- @visible_sites}
                class="group hover:bg-gray-50 dark:hover:bg-gray-850/60"
              >
                <td class="sticky left-0 z-10 bg-white dark:bg-gray-900 group-hover:bg-gray-50 dark:group-hover:bg-gray-850 px-4 py-2.5">
                  <div class="flex items-center gap-x-2.5 min-w-0">
                    <PlausibleWeb.Live.Sites.favicon domain={site.domain} />
                    <span class="truncate font-medium text-gray-900 dark:text-gray-100">
                      {site.domain}
                    </span>
                  </div>
                </td>
                <td
                  :for={person <- @people}
                  class="px-3 py-2 border-l border-gray-200 dark:border-gray-750"
                >
                  <.cell person={person} site={site} />
                </td>
              </tr>
              <tr :if={@visible_sites == []}>
                <td
                  colspan={length(@people) + 1}
                  class="px-4 py-8 text-center text-gray-500 dark:text-gray-400"
                >
                  {if @sites == [],
                    do: "This team has no sites yet.",
                    else: "No sites match \"#{@search}\"."}
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <p :if={not @limited?} class="mt-4 text-sm text-gray-500 dark:text-gray-400">
          Everyone in this team sees every site. Add a person to give access to specific sites only,
          or use the menu next to a team member to limit their access.
        </p>

        <div class="mt-4 flex flex-wrap gap-x-6 gap-y-1 text-xs text-gray-500 dark:text-gray-400">
          <span>
            <b class="font-medium text-gray-700 dark:text-gray-300">Viewer</b>: sees the dashboard
          </span>
          <span>
            <b class="font-medium text-gray-700 dark:text-gray-300">Editor</b>: can also change site settings and goals
          </span>
          <span>
            Removing someone's last site removes them from the team.
          </span>
        </div>
      </.tile>
    </section>
    """
  end

  attr(:person, :map, required: true)
  attr(:current_user, :any, required: true)

  defp person_header(assigns) do
    ~H"""
    <div class="flex items-start justify-between gap-x-1">
      <div class="flex flex-col gap-y-1.5 min-w-0">
        <img
          :if={@person.user}
          src={Plausible.Auth.User.profile_img_url(@person.user)}
          class="size-7 rounded-full"
        />
        <span
          :if={!@person.user}
          class="size-7 rounded-full bg-gray-100 dark:bg-gray-750 flex items-center justify-center"
        >
          <Heroicons.envelope class="size-4 text-gray-500 dark:text-gray-400" />
        </span>
        <div class="min-w-0">
          <p
            class="truncate font-medium text-gray-900 dark:text-gray-100"
            title={@person.name || @person.email}
          >
            {@person.name || @person.email}
          </p>
          <p
            :if={@person.name}
            class="truncate text-xs font-normal text-gray-500 dark:text-gray-400"
            title={@person.email}
          >
            {@person.email}
          </p>
        </div>
        <.pill color={pill_color(@person)} class="self-start">{role_label(@person)}</.pill>
      </div>

      <PrimaDropdown.dropdown :if={menu?(@person, @current_user)} id={"menu-#{@person.id}"}>
        <PrimaDropdown.dropdown_trigger
          as={&button/1}
          theme="secondary"
          mt?={false}
          class="!p-1 !border-0 !bg-transparent !shadow-none"
        >
          <Heroicons.ellipsis_vertical class="size-4 text-gray-500 dark:text-gray-400" />
        </PrimaDropdown.dropdown_trigger>
        <PrimaDropdown.dropdown_menu>
          <%= if @person.kind == :member do %>
            <PrimaDropdown.dropdown_item
              phx-click="limit"
              phx-value-membership={@person.membership_id}
            >
              <Heroicons.lock_closed class={PrimaDropdown.dropdown_item_icon_class()} />
              Limit to specific sites
            </PrimaDropdown.dropdown_item>
          <% else %>
            <PrimaDropdown.dropdown_item
              phx-click="set-all"
              phx-value-person={@person.id}
              phx-value-role="viewer"
            >
              <Heroicons.eye class={PrimaDropdown.dropdown_item_icon_class()} /> Viewer on all sites
            </PrimaDropdown.dropdown_item>
            <PrimaDropdown.dropdown_item
              phx-click="set-all"
              phx-value-person={@person.id}
              phx-value-role="editor"
            >
              <Heroicons.pencil_square class={PrimaDropdown.dropdown_item_icon_class()} />
              Editor on all sites
            </PrimaDropdown.dropdown_item>
            <PrimaDropdown.dropdown_item
              :if={@person.kind == :guest}
              phx-click="make-member"
              phx-value-membership={@person.membership_id}
            >
              <Heroicons.user_group class={PrimaDropdown.dropdown_item_icon_class()} />
              Make team member
            </PrimaDropdown.dropdown_item>
            <PrimaDropdown.dropdown_item
              phx-click="set-all"
              phx-value-person={@person.id}
              phx-value-role="none"
              data-confirm={remove_confirm(@person)}
            >
              <Heroicons.x_mark class={PrimaDropdown.dropdown_item_icon_class()} />
              {if @person.kind == :invitation, do: "Cancel invitation", else: "Remove from team"}
            </PrimaDropdown.dropdown_item>
          <% end %>
        </PrimaDropdown.dropdown_menu>
      </PrimaDropdown.dropdown>
    </div>
    """
  end

  attr(:person, :map, required: true)
  attr(:site, :map, required: true)

  defp cell(%{person: %{kind: :member}} = assigns) do
    ~H"""
    <span
      class="inline-flex items-center gap-x-1.5 text-gray-400 dark:text-gray-500"
      title="Team members see every site"
    >
      <Heroicons.check class="size-4" /> All sites
    </span>
    """
  end

  defp cell(assigns) do
    assigns = assign(assigns, :role, Map.get(assigns.person.access, assigns.site.id))

    ~H"""
    <form phx-change="set" class="m-0">
      <input type="hidden" name="person" value={@person.id} />
      <input type="hidden" name="site" value={@site.id} />
      <select
        name="role"
        aria-label={"Access of #{@person.email} to #{@site.domain}"}
        class={
          [
            "block w-full rounded-md border py-1.5 pl-2.5 pr-8 text-sm cursor-pointer focus:ring-indigo-500 focus:border-indigo-500",
            cond do
              is_nil(@role) ->
                "border-gray-200 bg-white text-gray-400 dark:border-gray-750 dark:bg-gray-900 dark:text-gray-500"

              # pending invitation: same colors as Plausible's "Invited" pill
              @person.kind == :invitation ->
                "border-yellow-200 bg-yellow-50 text-yellow-800 font-medium dark:border-yellow-500/30 dark:bg-yellow-500/10 dark:text-yellow-200"

              true ->
                "border-indigo-200 bg-indigo-50 text-indigo-800 font-medium dark:border-indigo-500/40 dark:bg-indigo-500/15 dark:text-indigo-200"
            end
          ]
        }
        title={if @person.kind == :invitation and @role, do: "Invitation not accepted yet"}
      >
        <option value="none" selected={is_nil(@role)}>No access</option>
        <option value="viewer" selected={@role == :viewer}>
          Viewer
        </option>
        <option value="editor" selected={@role == :editor}>
          Editor
        </option>
      </select>
    </form>
    """
  end

  attr(:sites, :list, required: true)
  attr(:form, :map, required: true)

  defp add_person_form(assigns) do
    ~H"""
    <form
      id="add-person"
      phx-change="add-change"
      phx-submit="add-submit"
      class="mt-5 rounded-md border border-gray-200 dark:border-gray-750 p-5 flex flex-col gap-y-5"
    >
      <div class="grid grid-cols-1 sm:grid-cols-3 gap-4">
        <div class="sm:col-span-2">
          <.input
            type="email"
            name="email"
            value={@form["email"]}
            label="E-mail"
            placeholder="name@example.com"
            autocomplete="off"
            mt?={false}
          />
        </div>
        <.input
          type="select"
          name="role"
          value={@form["role"]}
          label="Access"
          options={[{"Viewer", "viewer"}, {"Editor", "editor"}]}
          mt?={false}
        />
      </div>

      <div>
        <div class="flex items-center justify-between mb-2">
          <span class="text-sm font-medium text-gray-700 dark:text-gray-300">
            Sites <span class="font-normal text-gray-500">({length(@form["sites"])} selected)</span>
          </span>
          <span class="flex gap-x-4 text-sm">
            <a
              href="#"
              phx-click="add-select-all"
              phx-value-all="true"
              class="text-indigo-600 dark:text-indigo-400 hover:underline"
            >
              Select all
            </a>
            <a
              href="#"
              phx-click="add-select-all"
              phx-value-all="false"
              class="text-indigo-600 dark:text-indigo-400 hover:underline"
            >
              Clear
            </a>
          </span>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-2 max-h-64 overflow-y-auto">
          <label
            :for={site <- @sites}
            class={[
              "flex items-center gap-x-2.5 rounded-md border px-3 py-2 cursor-pointer text-sm",
              if(to_string(site.id) in @form["sites"],
                do: "border-indigo-300 bg-indigo-50 dark:border-indigo-500/50 dark:bg-indigo-500/10",
                else: "border-gray-200 dark:border-gray-750 hover:bg-gray-50 dark:hover:bg-gray-850"
              )
            ]}
          >
            <input
              type="checkbox"
              name="sites[]"
              value={site.id}
              checked={to_string(site.id) in @form["sites"]}
              class="rounded border-gray-300 dark:border-gray-600 text-indigo-600 focus:ring-indigo-500 dark:bg-gray-800"
            />
            <PlausibleWeb.Live.Sites.favicon domain={site.domain} />
            <span class="truncate text-gray-900 dark:text-gray-100">{site.domain}</span>
          </label>
        </div>
      </div>

      <p class="text-xs text-gray-500 dark:text-gray-400">
        Guests of this team get access right away. Everyone else gets an invitation e-mail for each site
        and sees the sites after accepting.
      </p>

      <div class="flex gap-x-3">
        <.button type="submit" mt?={false}>Give access</.button>
        <.button type="button" theme="secondary" phx-click="toggle-add" mt?={false}>Cancel</.button>
      </div>
    </form>
    """
  end

  defp filter_sites(sites, ""), do: sites

  defp filter_sites(sites, search) do
    term = String.downcase(String.trim(search))
    Enum.filter(sites, &String.contains?(String.downcase(&1.domain), term))
  end

  defp menu?(%{kind: :member, role: :owner}, _), do: false
  defp menu?(%{kind: :member, user: %{id: id}}, %{id: id}), do: false
  defp menu?(_, _), do: true

  defp role_label(%{kind: :invitation}), do: "Invited"
  defp role_label(%{kind: :guest}), do: "Guest"
  defp role_label(%{role: role}), do: role |> to_string() |> String.capitalize()

  defp pill_color(%{kind: :invitation}), do: :yellow
  defp pill_color(%{kind: :guest}), do: :indigo
  defp pill_color(_), do: :gray

  defp remove_confirm(%{kind: :invitation, email: email}),
    do: "Cancel all invitations for #{email}?"

  defp remove_confirm(%{email: email}),
    do: "Remove #{email} from all sites? They will no longer be part of the team."
end
