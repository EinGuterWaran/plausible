defmodule PlausibleWeb.Plus.Live.MainGoal do
  @moduledoc """
  Plausible Plus: star next to a goal in Site settings → Goals. Goals with a star count for the
  conversion rate (`PlausiblePlus.MainGoals`).
  """
  use PlausibleWeb, :live_component

  alias PlausiblePlus.MainGoals

  def update_many(assigns_sockets) do
    main = assigns_sockets |> Enum.map(fn {assigns, _} -> assigns.goal.id end) |> MainGoals.ids()

    Enum.map(assigns_sockets, fn {assigns, socket} ->
      assign(socket, goal: assigns.goal, main?: assigns.goal.id in main)
    end)
  end

  # the goal comes from the settings page, which only editors of the site can open
  def handle_event("toggle", _params, socket) do
    MainGoals.toggle(socket.assigns.goal)
    {:noreply, assign(socket, main?: MainGoals.ids([socket.assigns.goal.id]) != [])}
  end

  def render(assigns) do
    assigns =
      assign(assigns,
        label:
          if(assigns.main?,
            do: "Counts for the conversion rate",
            else: "Count for the conversion rate"
          )
      )

    ~H"""
    <button
      id={"main-goal-#{@goal.id}"}
      type="button"
      phx-click="toggle"
      phx-target={@myself}
      title={@label}
      aria-label={"#{@label}: #{@goal}"}
      aria-pressed={to_string(@main?)}
      class="mt-1 inline-flex size-8 items-center justify-center rounded-md hover:bg-gray-100 dark:hover:bg-gray-800"
    >
      <Heroicons.star :if={@main?} solid class="size-5 text-yellow-500" />
      <Heroicons.star :if={not @main?} class="size-5 text-gray-400 dark:text-gray-500" />
    </button>
    """
  end

  def hint(assigns) do
    ~H"""
    <p class="text-sm text-gray-500 dark:text-gray-400 text-pretty">
      Goals with a star count for the conversion rate in “What you shipped”. Without any star, all custom events count except 404.
    </p>
    """
  end
end
