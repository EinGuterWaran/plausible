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
    <PrimaDropdown.dropdown id="plus-period-dropdown">
      <PrimaDropdown.dropdown_trigger
        as={&button/1}
        theme="secondary"
        mt?={false}
        class="min-w-40 justify-between"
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

  attr(:sort, :string, required: true)

  def dropdown(assigns) do
    assigns = assign(assigns, options: SiteSort.options(), label: SiteSort.label(assigns.sort))

    ~H"""
    <PrimaDropdown.dropdown id="plus-sort-dropdown">
      <PrimaDropdown.dropdown_trigger
        as={&button/1}
        theme="secondary"
        mt?={false}
        class="min-w-40 justify-between"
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
