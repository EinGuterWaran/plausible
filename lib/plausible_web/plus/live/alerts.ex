defmodule PlausibleWeb.Plus.Live.Alerts do
  @moduledoc """
  Plausible Plus: Slack alerts for all sites of the team (tracking stopped,
  traffic drop, traffic spike). Checked every hour.
  """
  use PlausibleWeb, :live_view

  alias PlausiblePlus.Alerts

  def mount(_params, %{"team_id" => team_id}, socket) do
    team = Plausible.Repo.get!(Plausible.Teams.Team, team_id)
    {:ok, socket |> assign(team: team, error: nil, editing?: false) |> load()}
  end

  defp load(socket), do: assign(socket, settings: Alerts.get(socket.assigns.team))

  def handle_event("save-webhook", %{"webhook_url" => url}, socket) do
    case Alerts.put_webhook(socket.assigns.team, url) do
      :ok ->
        {:noreply,
         socket
         |> assign(error: nil, editing?: false)
         |> load()
         |> put_flash(:success, "Slack is connected. Send a test message to check it.")}

      {:error, message} ->
        {:noreply, assign(socket, error: message)}
    end
  end

  def handle_event("edit-webhook", _, socket), do: {:noreply, assign(socket, editing?: true)}

  def handle_event("cancel-edit", _, socket),
    do: {:noreply, assign(socket, editing?: false, error: nil)}

  def handle_event("remove-webhook", _, socket) do
    :ok = Alerts.put_webhook(socket.assigns.team, nil)

    {:noreply,
     socket |> load() |> put_flash(:success, "Slack is disconnected. No more alerts are sent.")}
  end

  def handle_event("test", _, socket) do
    case Alerts.send_test(socket.assigns.team) do
      :ok ->
        {:noreply, put_flash(socket, :success, "Test message sent. Check your Slack channel.")}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, "Could not send: #{message}")}
    end
  end

  def handle_event("toggle", %{"kind" => kind}, socket) do
    kind = Enum.find(Alerts.kinds(), &(Atom.to_string(&1) == kind))

    if kind do
      :ok = Alerts.put_kind(socket.assigns.team, kind, not socket.assigns.settings[kind])
    end

    {:noreply, load(socket)}
  end

  @kind_texts [
    tracking_stopped:
      {"Tracking stopped",
       "A site has had no pageviews for clearly longer than its longest quiet stretch of the past week (at least 4 hours). You also get a message when it is back."},
    traffic_spike:
      {"Traffic spike",
       "The last hour had at least 3 times the usual visitors (and at least 30), with the top source."},
    traffic_drop:
      {"Traffic drop",
       "The last 24 hours had at most half the usual visitors. One message per drop, only for sites with at least 50 visitors a day."}
  ]

  def render(assigns) do
    assigns = assign(assigns, kind_texts: @kind_texts)

    ~H"""
    <section id="plus-alerts">
      <.flash_messages flash={@flash} />

      <.tile>
        <:title>
          <a id="slack">Slack</a>
        </:title>
        <:subtitle>
          Alerts for all sites of this team go to one Slack channel. Plausible checks every hour.
        </:subtitle>

        <%= if @settings.webhook_url && not @editing? do %>
          <div class="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div class="flex items-center gap-x-3 min-w-0">
              <span class="size-2 shrink-0 rounded-full bg-green-500"></span>
              <div class="min-w-0">
                <p class="text-sm font-medium text-gray-900 dark:text-gray-100">Connected</p>
                <p class="text-sm text-gray-500 dark:text-gray-400 truncate">
                  {Alerts.masked(@settings.webhook_url)}
                </p>
              </div>
            </div>
            <div class="flex items-center gap-2 shrink-0">
              <.button phx-click="test" theme="secondary" mt?={false}>Send test message</.button>
              <.button phx-click="edit-webhook" theme="secondary" mt?={false}>Change</.button>
              <.button
                phx-click="remove-webhook"
                theme="danger"
                mt?={false}
                data-confirm="Disconnect Slack? No more alerts will be sent."
              >
                Disconnect
              </.button>
            </div>
          </div>
        <% else %>
          <form phx-submit="save-webhook" class="flex flex-col gap-y-3 max-w-xl">
            <label for="webhook_url" class="text-sm font-medium text-gray-900 dark:text-gray-100">
              Slack webhook URL
            </label>
            <.input
              id="webhook_url"
              type="password"
              name="webhook_url"
              value=""
              placeholder="https://hooks.slack.com/services/…"
              autocomplete="off"
              mt?={false}
            />
            <p class="text-sm text-gray-500 dark:text-gray-400">
              In your Slack app, open Incoming Webhooks and copy the URL of the channel. Treat it like a password.
            </p>
            <p
              :if={@error}
              class="text-sm rounded-md p-3 bg-red-100 dark:bg-red-900/30 text-gray-900 dark:text-gray-100"
            >
              {@error}
            </p>
            <div class="flex items-center gap-2">
              <.button type="submit" mt?={false}>Connect</.button>
              <.button
                :if={@editing?}
                type="button"
                phx-click="cancel-edit"
                theme="secondary"
                mt?={false}
              >
                Cancel
              </.button>
            </div>
          </form>
        <% end %>
      </.tile>

      <.tile>
        <:title>
          <a id="alert-types">Alert types</a>
        </:title>
        <:subtitle>
          "Usual" is the average of the same time on the 7 days before. Per site, a spike is reported at most every 12 hours and a drop at most once a day.
        </:subtitle>

        <div class="flex flex-col">
          <div
            :for={{kind, {label, help}} <- @kind_texts}
            id={"plus-alert-#{kind}"}
            x-data={"{ on: #{@settings[kind]} }"}
          >
            <.toggle_field
              id={"alert-#{kind}"}
              js_active_var="on"
              label={label}
              help_text={help}
              phx-click="toggle"
              phx-value-kind={kind}
              mt?={kind != :tracking_stopped}
            />
          </div>
        </div>
      </.tile>
    </section>
    """
  end
end
