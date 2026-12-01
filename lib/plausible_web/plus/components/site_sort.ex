defmodule PlausibleWeb.Plus.Components.SiteSort do
  @moduledoc """
  Plausible Plus: sort dropdown for the sites list, built from Plausible's
  own dropdown and button components so it looks like the rest of the UI.
  """
  use Phoenix.Component

  import PlausibleWeb.Components.Generic, only: [button: 1]

  alias PlausibleWeb.Components.PrimaDropdown
  alias PlausiblePlus.{SitePeriod, SiteSort}

  attr(:period, :string, required: true)

  def period_dropdown(assigns) do
    assigns =
      assign(assigns, options: SitePeriod.options(), label: SitePeriod.label(assigns.period))

    ~H"""
    <PrimaDropdown.dropdown id="plus-period-dropdown" class="flex-1 min-w-0 lg:flex-none">
      <PrimaDropdown.dropdown_trigger
        as={&button/1}
        theme="secondary"
        mt?={false}
        class="w-full lg:w-auto lg:min-w-40 justify-between"
        data-test-id="plus-period-trigger"
      >
        {@label}
        <Heroicons.chevron_down mini class="size-4" />
      </PrimaDropdown.dropdown_trigger>
      <PrimaDropdown.dropdown_menu>
        <PrimaDropdown.dropdown_item
          :for={{value, label} <- @options}
          phx-click="plus-set-period"
          phx-value-period={value}
        >
          <Heroicons.check class={[
            PrimaDropdown.dropdown_item_icon_class(),
            value != @period && "invisible"
          ]} />
          {label}
        </PrimaDropdown.dropdown_item>
      </PrimaDropdown.dropdown_menu>
    </PrimaDropdown.dropdown>
    """
  end

  attr(:count, :any, default: nil)

  # like the "current visitors" indicator on a site dashboard; a click
  # switches the list to realtime
  def current_visitors(assigns) do
    ~H"""
    <button
      :if={is_integer(@count)}
      type="button"
      phx-click="plus-set-period"
      phx-value-period="realtime"
      title="Show realtime numbers"
      data-test-id="plus-current-visitors"
      class="flex items-center gap-x-2 lg:pl-2 text-sm font-bold text-gray-700 dark:text-gray-300 whitespace-nowrap hover:text-gray-900 dark:hover:text-gray-100"
    >
      <span class="relative flex size-2">
        <span class="motion-safe:animate-ping absolute inline-flex size-full rounded-full bg-green-400 opacity-75">
        </span>
        <span class="relative inline-flex size-2 rounded-full bg-green-500"></span>
      </span>
      {@count} current visitor{if @count == 1, do: "", else: "s"}
    </button>
    """
  end

  attr(:sort, :string, required: true)

  def dropdown(assigns) do
    assigns = assign(assigns, options: SiteSort.options(), label: SiteSort.label(assigns.sort))

    ~H"""
    <PrimaDropdown.dropdown id="plus-sort-dropdown" class="flex-1 min-w-0 lg:flex-none">
      <PrimaDropdown.dropdown_trigger
        as={&button/1}
        theme="secondary"
        mt?={false}
        class="w-full lg:w-auto lg:min-w-40 justify-between"
        data-test-id="plus-sort-trigger"
      >
        {@label}
        <Heroicons.chevron_down mini class="size-4" />
      </PrimaDropdown.dropdown_trigger>
      <PrimaDropdown.dropdown_menu>
        <PrimaDropdown.dropdown_item
          :for={{value, label} <- @options}
          phx-click="plus-set-sort"
          phx-value-sort={value}
        >
          <Heroicons.check class={[
            PrimaDropdown.dropdown_item_icon_class(),
            value != @sort && "invisible"
          ]} />
          {label}
        </PrimaDropdown.dropdown_item>
      </PrimaDropdown.dropdown_menu>
    </PrimaDropdown.dropdown>
    """
  end
end
