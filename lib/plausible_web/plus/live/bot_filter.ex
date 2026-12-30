defmodule PlausibleWeb.Plus.Live.BotFilter do
  @moduledoc """
  Plausible Plus: switch on the sites page that hides obvious bots, for all sites of the team or
  those of the selected label. It is the same setting as the robot icon on a dashboard
  (`PlausiblePlus.Bots`), so the numbers here and there always match.
  """
  use PlausibleWeb, :live_component

  import Ecto.Query

  alias PlausiblePlus.{Bots, ConsolidatedView, SitePeriod}

  @live_periods ["realtime", "60m"]

  def update(assigns, socket) do
    socket = socket |> assign(assigns) |> assign_new(:counts, fn -> nil end)
    %{team: team, label: label, period: period, user: user} = socket.assigns
    scope = {team.id, label && label.site_ids, period}

    # the sites page updates every 30 seconds, only count again when something else is shown
    if socket.assigns[:scope] == scope do
      {:ok, socket}
    else
      sites = sites(team, label)

      {:ok,
       socket
       |> assign(scope: scope, sites: sites, counts: nil)
       |> assign(can_edit?: ConsolidatedView.can_manage?(user, team))
       |> assign_enabled()
       |> count()}
    end
  end

  defp sites(team, label) do
    query = from(s in Plausible.Site.regular(), where: s.team_id == ^team.id)
    query = if label, do: where(query, [s], s.id in ^label.site_ids), else: query
    Plausible.Repo.all(query)
  end

  defp assign_enabled(socket) do
    assign(socket, enabled_ids: Bots.enabled_ids(Enum.map(socket.assigns.sites, & &1.id)))
  end

  # in the background, the cards do not wait for it
  defp count(socket) do
    %{sites: sites, period: period, scope: scope} = socket.assigns

    if connected?(socket) and period not in @live_periods do
      start_async(socket, :count, fn -> {scope, SitePeriod.bots(sites, period)} end)
    else
      socket
    end
  end

  def handle_async(:count, {:ok, {scope, counts}}, socket) do
    if scope == socket.assigns.scope,
      do: {:noreply, assign(socket, counts: counts)},
      else: {:noreply, socket}
  end

  # the switch works without the numbers
  def handle_async(:count, {:exit, _reason}, socket), do: {:noreply, socket}

  def handle_event("toggle", _params, socket) do
    if socket.assigns.can_edit? do
      ids = Enum.map(socket.assigns.sites, & &1.id)
      if all_on?(socket.assigns), do: Bots.disable(ids), else: Bots.enable(ids)
      send(self(), :plus_bots_changed)
      {:noreply, assign_enabled(socket)}
    else
      {:noreply, socket}
    end
  end

  defp all_on?(%{sites: sites, enabled_ids: enabled}), do: length(enabled) == length(sites)

  # ---------- view ----------

  def render(assigns) do
    assigns =
      assign(assigns,
        all_on?: all_on?(assigns),
        some_on?: assigns.enabled_ids != [],
        live?: assigns.period in @live_periods,
        visitors: sum(assigns.counts, :visitors),
        bots: sum(assigns.counts, :bots),
        hidden: assigns.counts |> only(assigns.enabled_ids) |> sum(:bots)
      )

    ~H"""
    <div
      id="plus-bot-filter"
      class={["relative", @sites == [] && "hidden"]}
      phx-click-away={JS.hide(to: "#plus-bot-filter-panel")}
      phx-window-keydown={JS.hide(to: "#plus-bot-filter-panel")}
      phx-key="Escape"
    >
      <button
        type="button"
        phx-click={JS.toggle(to: "#plus-bot-filter-panel")}
        aria-controls="plus-bot-filter-panel"
        aria-label={if @some_on?, do: "Bots are hidden", else: "Hide bots"}
        title={if @some_on?, do: "Bots are hidden", else: "Hide bots"}
        data-test-id="plus-bot-filter"
        class={[
          "flex items-center gap-x-1.5 p-2 text-sm font-medium whitespace-nowrap transition-colors hover:text-indigo-600 dark:hover:text-indigo-400",
          if(@some_on?,
            do: "text-indigo-600 dark:text-indigo-400",
            else: "text-gray-600 dark:text-gray-400"
          )
        ]}
      >
        <.robot_icon />
        <span :if={@some_on? and not @live? and @hidden > 0} class="lg:hidden xl:inline">
          {number(@hidden)} {if @hidden == 1, do: "bot", else: "bots"} hidden
        </span>
      </button>

      <div
        id="plus-bot-filter-panel"
        role="dialog"
        aria-label="Bots"
        class="hidden absolute right-0 top-full mt-1 z-30 w-72 rounded-md bg-white dark:bg-gray-800 shadow-lg ring-1 ring-black/5 dark:ring-white/10 p-4 text-sm text-gray-600 dark:text-gray-300"
      >
        <div class="flex items-center justify-between gap-x-4">
          <span id="plus-bot-filter-title" class="font-bold text-gray-900 dark:text-gray-100">
            Hide obvious bots
          </span>
          <button
            type="button"
            role="switch"
            aria-checked={to_string(@all_on?)}
            aria-labelledby="plus-bot-filter-title"
            disabled={not @can_edit?}
            phx-click="toggle"
            phx-target={@myself}
            data-test-id="plus-bot-filter-switch"
            class={[
              "relative shrink-0 w-9 h-5 rounded-full transition-colors phx-click-loading:opacity-60 focus-visible:ring-2 focus-visible:ring-indigo-500 focus-visible:ring-offset-2 dark:ring-offset-gray-800",
              if(@all_on?, do: "bg-indigo-600", else: "bg-gray-300 dark:bg-gray-600"),
              if(@can_edit?, do: "cursor-pointer", else: "opacity-60 cursor-not-allowed")
            ]}
          >
            <span class={[
              "absolute left-0.5 top-0.5 size-4 rounded-full bg-white transition-transform",
              @all_on? && "translate-x-4"
            ]}>
            </span>
          </button>
        </div>
        <p class="mt-1 text-gray-500 dark:text-gray-400">{scope_text(assigns)}</p>
        <p :if={@live?} class="mt-3">
          Live numbers include everybody. A visit is judged after 30 minutes.
        </p>
        <p :if={not @live? and is_nil(@counts)} class="mt-3">Counting bots…</p>
        <p :if={not @live? and is_map(@counts)} class="mt-3">
          {number(@bots)} of {number(@visitors)} visitors in this period look like bots{share(
            @bots,
            @visitors
          )}.
        </p>
        <p class="mt-2">
          They come without a source, open one page and then never send anything again. Nothing is
          deleted, you can switch this off at any time.
        </p>
        <p class="mt-2">
          Imported data cannot be filtered, so comparisons with that time look worse than they are.
        </p>
        <p :if={not @can_edit?} class="mt-2">Owners and admins of the team can change this.</p>
      </div>
    </div>
    """
  end

  defp scope_text(%{sites: sites, enabled_ids: enabled, label: label}) do
    total = length(sites)
    where = if label, do: " in #{label.name}", else: ""

    case length(enabled) do
      ^total when total == 1 -> "On for 1 site#{where}"
      ^total -> "On for all #{total} sites#{where}"
      0 -> "Off for all sites#{where}"
      on -> "On for #{on} of #{total} sites#{where}"
    end
  end

  defp only(nil, _ids), do: nil
  defp only(counts, ids), do: Map.take(counts, ids)

  defp sum(nil, _key), do: 0

  defp sum(counts, key),
    do: counts |> Map.values() |> Enum.map(&Map.fetch!(&1, key)) |> Enum.sum()

  defp share(0, _visitors), do: ""
  defp share(bots, visitors), do: " (#{max(1, round(bots / visitors * 100))}%)"

  defp number(n), do: PlausibleWeb.TextHelpers.number_format(n)

  defp robot_icon(assigns) do
    ~H"""
    <svg
      class="size-5 lg:size-4"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="2"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
    >
      <path d="M12 7V3M5 7h14a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2Z" />
      <path d="M9 12v2M15 12v2" />
    </svg>
    """
  end
end
