defmodule PlausibleWeb.Plus.Live.FunnelSettings do
  @moduledoc """
  Plausible Plus: funnel management in the site settings (Community Edition).
  """
  use PlausibleWeb, :live_view

  alias PlausiblePlus.{Funnel, Funnels}

  def mount(_params, %{"domain" => domain}, socket) do
    socket =
      socket
      |> assign_new(:site, fn %{current_user: current_user} ->
        Plausible.Sites.get_for_user!(current_user, domain,
          roles: [:owner, :admin, :editor, :super_admin]
        )
      end)

    site = socket.assigns.site

    {:ok,
     assign(socket,
       domain: domain,
       funnels: Funnels.list(site),
       goals: Plausible.Goals.for_site(site),
       editing: nil,
       form: blank_form(),
       error: nil
     )}
  end

  def render(assigns) do
    ~H"""
    <section id="funnel-settings-main">
      <.flash_messages flash={@flash} />
      <.tile docs="funnel-analysis">
        <:title>Funnels</:title>
        <:subtitle>
          Follow your visitors through a series of steps and see where they drop off.
          Funnels are shown on the dashboard in the "Funnels" tab.
        </:subtitle>

        <%= if @editing do %>
          <form id="funnel-form" phx-submit="save" phx-change="change" class="flex flex-col gap-y-4">
            <div
              :if={@error}
              class="rounded-md p-4 bg-red-100 dark:bg-red-900/30 text-sm text-gray-900 dark:text-gray-100"
            >
              {@error}
            </div>
            <.input
              name="name"
              value={@form["name"]}
              label="Name"
              placeholder="e.g. From TSR to Start Page"
              autocomplete="off"
              mt?={false}
            />
            <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <.input
                type="select"
                name="scope"
                value={@form["scope"]}
                label="Count"
                options={[
                  {"Per visit (all steps in one visit)", "session"},
                  {"Per visitor (steps can span visits)", "visitor"}
                ]}
                mt?={false}
              />
              <.input
                type="select"
                name="mode"
                value={@form["mode"]}
                label="Order"
                options={[
                  {"Other activity between steps allowed", "sequential"},
                  {"Steps directly in a row", "strict"}
                ]}
                mt?={false}
              />
            </div>
            <div>
              <p class="text-sm block font-medium dark:text-gray-100 mb-1.5">Steps</p>
              <p class="text-sm text-gray-500 dark:text-gray-400 mb-3">
                Pick a goal, or enter a page path (wildcards * and ** work like in goals) or a custom event name.
              </p>
              <div class="flex flex-col gap-2">
                <div :for={i <- 0..(Funnel.max_steps() - 1)} class="flex items-center gap-2">
                  <span class="w-6 text-sm font-medium text-gray-500 dark:text-gray-400">
                    {i + 1}.
                  </span>
                  <select
                    name={"kind[#{i}]"}
                    class="w-1/2 text-sm text-gray-900 dark:text-white dark:bg-gray-750 block pl-3.5 py-2.5 border-gray-300 dark:border-gray-800 transition-all duration-150 focus:outline-none focus:ring-3 focus:ring-indigo-500/20 dark:focus:ring-indigo-500/25 focus:border-indigo-500 rounded-md"
                  >
                    <option value="">
                      {if i < Funnel.min_steps(), do: "Choose a step", else: "No step"}
                    </option>
                    <optgroup label="Goals">
                      <option
                        :for={goal <- @goals}
                        value={"goal:#{goal.id}"}
                        selected={kind_at(@form, i) == "goal:#{goal.id}"}
                      >
                        {Plausible.Goal.display_name(goal)}
                      </option>
                    </optgroup>
                    <optgroup label="Custom">
                      <option value="page" selected={kind_at(@form, i) == "page"}>Page path …</option>
                      <option value="event" selected={kind_at(@form, i) == "event"}>
                        Custom event …
                      </option>
                    </optgroup>
                  </select>
                  <input
                    type="text"
                    name={"value[#{i}]"}
                    value={value_at(@form, i)}
                    placeholder="/path or event name"
                    disabled={kind_at(@form, i) not in ["page", "event"]}
                    class="w-1/2 text-sm text-gray-900 dark:text-white dark:bg-gray-750 block pl-3.5 py-2.5 border-gray-300 dark:border-gray-800 transition-all duration-150 focus:outline-none focus:ring-3 focus:ring-indigo-500/20 dark:focus:ring-indigo-500/25 focus:border-indigo-500 rounded-md disabled:bg-gray-100 disabled:dark:bg-gray-800 disabled:border-gray-200 disabled:dark:border-gray-800 disabled:cursor-not-allowed"
                  />
                </div>
              </div>
            </div>
            <div class="flex gap-2">
              <.button type="submit" mt?={false}>
                {if @editing == :new, do: "Add funnel", else: "Save funnel"}
              </.button>
              <.button type="button" theme="secondary" phx-click="cancel" mt?={false}>Cancel</.button>
            </div>
          </form>
        <% else %>
          <div class="flex justify-end mb-2">
            <.button phx-click="new" mt?={false}>Add funnel</.button>
          </div>
          <p :if={@funnels == []} class="text-sm text-gray-500 dark:text-gray-400 py-6 text-center">
            No funnels yet.
          </p>
          <.table :if={@funnels != []} rows={@funnels}>
            <:thead>
              <.th>Name</.th>
              <.th hide_on_mobile>Steps</.th>
              <.th invisible>Actions</.th>
            </:thead>
            <:tbody :let={funnel}>
              <.td truncate max_width="max-w-64">
                <div class="font-medium text-sm">{funnel.name}</div>
                <div class="text-gray-400 dark:text-gray-500 truncate">
                  {if funnel.scope == "visitor", do: "Per visitor", else: "Per visit"} · {if funnel.mode ==
                                                                                               "strict",
                                                                                             do:
                                                                                               "Steps directly in a row",
                                                                                             else:
                                                                                               "Other activity allowed"}
                </div>
              </.td>
              <.td hide_on_mobile>
                <span class="inline-flex items-center text-xs font-medium py-1 px-2 rounded-md bg-gray-100 text-gray-800 dark:bg-gray-750 dark:text-gray-200">
                  {length(funnel.steps)} steps
                </span>
              </.td>
              <.td actions>
                <.edit_button
                  phx-click="edit"
                  phx-value-id={funnel.id}
                  id={"edit-funnel-#{funnel.id}"}
                />
                <.delete_button
                  phx-click="delete"
                  phx-value-id={funnel.id}
                  id={"delete-funnel-#{funnel.id}"}
                  data-confirm={"Are you sure you want to remove the funnel \"#{funnel.name}\"? Your analytics data stays intact."}
                />
              </.td>
            </:tbody>
          </.table>
        <% end %>
      </.tile>
    </section>
    """
  end

  def handle_event("new", _, socket) do
    {:noreply, assign(socket, editing: :new, form: blank_form(), error: nil)}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    funnel = Funnels.get(socket.assigns.site, String.to_integer(id))
    {:noreply, assign(socket, editing: funnel.id, form: form_from_funnel(funnel), error: nil)}
  end

  def handle_event("cancel", _, socket) do
    {:noreply, assign(socket, editing: nil, error: nil)}
  end

  def handle_event("change", params, socket) do
    {:noreply, assign(socket, form: Map.merge(socket.assigns.form, form_params(params)))}
  end

  def handle_event("save", params, socket) do
    site = socket.assigns.site
    form = form_params(params)

    attrs = %{
      "name" => form["name"],
      "scope" => form["scope"],
      "mode" => form["mode"],
      "steps" => steps_from_form(form)
    }

    result =
      case socket.assigns.editing do
        :new -> Funnels.create(site, attrs)
        id -> Funnels.update(site, Funnels.get(site, id), attrs)
      end

    case result do
      {:ok, funnel} ->
        {:noreply,
         socket
         |> assign(editing: nil, error: nil, funnels: Funnels.list(site))
         |> put_live_flash(:success, "Funnel \"#{funnel.name}\" saved")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: form, error: error_message(changeset))}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    :ok = Funnels.delete(socket.assigns.site, String.to_integer(id))

    {:noreply,
     socket
     |> assign(funnels: Funnels.list(socket.assigns.site))
     |> put_live_flash(:success, "Funnel removed")}
  end

  defp blank_form,
    do: %{
      "name" => "",
      "scope" => "session",
      "mode" => "sequential",
      "kind" => %{},
      "value" => %{}
    }

  defp form_params(params) do
    %{
      "name" => params["name"] || "",
      "scope" => params["scope"] || "session",
      "mode" => params["mode"] || "sequential",
      "kind" => params["kind"] || %{},
      "value" => params["value"] || %{}
    }
  end

  defp form_from_funnel(funnel) do
    {kinds, values} =
      funnel.steps
      |> Enum.with_index()
      |> Enum.reduce({%{}, %{}}, fn {step, i}, {k, v} ->
        key = to_string(i)

        case step do
          %{"goal_id" => id} -> {Map.put(k, key, "goal:#{id}"), v}
          %{"type" => "page", "path" => p} -> {Map.put(k, key, "page"), Map.put(v, key, p)}
          %{"type" => "event", "name" => n} -> {Map.put(k, key, "event"), Map.put(v, key, n)}
        end
      end)

    %{
      "name" => funnel.name,
      "scope" => funnel.scope,
      "mode" => funnel.mode,
      "kind" => kinds,
      "value" => values
    }
  end

  defp kind_at(form, i), do: Map.get(form["kind"], to_string(i), "")
  defp value_at(form, i), do: Map.get(form["value"], to_string(i), "")

  defp steps_from_form(form) do
    for i <- 0..(Funnel.max_steps() - 1),
        step = step_at(kind_at(form, i), String.trim(value_at(form, i))),
        step != nil,
        do: step
  end

  defp step_at("goal:" <> id, _value), do: %{"goal_id" => String.to_integer(id)}
  defp step_at("page", value) when value != "", do: %{"type" => "page", "path" => value}
  defp step_at("event", value) when value != "", do: %{"type" => "event", "name" => value}
  defp step_at(_, _), do: nil

  defp error_message(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
    |> Enum.map_join(". ", fn {field, msgs} ->
      "#{String.capitalize(to_string(field))}: #{Enum.join(msgs, ", ")}"
    end)
  end
end
