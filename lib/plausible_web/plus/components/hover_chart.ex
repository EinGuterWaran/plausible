defmodule PlausibleWeb.Plus.Components.HoverChart do
  @moduledoc """
  Plausible Plus: Plausible's small visitors chart from the sites page, with
  the value of every point on hover (date or hour and visitors), like the
  big chart on a site's dashboard. Pure HTML and CSS on top of Plausible's
  own chart, no extra JavaScript.
  """
  use Phoenix.Component

  alias PlausibleWeb.Live.Components.Visitors

  attr(:intervals, :list, required: true)
  attr(:height, :integer, default: 80)
  attr(:tick, :integer, default: 20)
  attr(:unit, :atom, default: nil)
  attr(:timezone, :string, default: nil)

  def chart(assigns) do
    intervals = assigns.intervals
    count = length(intervals)
    max = intervals |> Enum.map(& &1.visitors) |> Enum.max(fn -> 0 end)
    unit = assigns.unit || guess_unit(intervals)

    points =
      intervals
      |> Enum.with_index()
      |> Enum.map(fn {point, i} ->
        frac = if count > 1, do: i / (count - 1), else: 0.5
        step = if count > 1, do: 100 / (count - 1), else: 100

        y =
          if max > 0,
            do: assigns.height - point.visitors * assigns.height / max,
            else: assigns.height

        %{
          left: Float.round(max(frac * 100 - step / 2, 0.0), 3),
          width: Float.round(min(step, 100 - max(frac * 100 - step / 2, 0.0)), 3),
          # position of the point inside its hover zone, in percent of the zone
          x_in_zone: zone_x(frac, step),
          top: Float.round((y + 1) / (assigns.height + 3) * 100, 2),
          align:
            cond do
              frac < 0.25 -> :left
              frac > 0.75 -> :right
              true -> :center
            end,
          label: label(Map.get(point, :interval), unit, assigns.timezone),
          visitors: point.visitors
        }
      end)

    assigns = assign(assigns, points: points)

    ~H"""
    <div class="relative">
      <Visitors.chart intervals={@intervals} height={@height} tick={@tick} />
      <div class="absolute inset-0">
        <div
          :for={p <- @points}
          class="absolute inset-y-0 group/pt"
          style={"left: #{p.left}%; width: #{p.width}%;"}
        >
          <div
            class="absolute inset-y-0 w-px bg-indigo-400/40 hidden group-hover/pt:block"
            style={"left: #{p.x_in_zone}%;"}
          >
          </div>
          <div
            class="absolute size-2 -ml-1 -mt-1 rounded-full bg-indigo-500 ring-2 ring-white dark:ring-gray-900 hidden group-hover/pt:block"
            style={"left: #{p.x_in_zone}%; top: #{p.top}%;"}
          >
          </div>
          <div
            class={[
              "absolute top-0 z-20 hidden group-hover/pt:block pointer-events-none whitespace-nowrap rounded-md bg-gray-900 dark:bg-gray-800 px-2.5 py-1.5 text-xs text-white shadow-lg ring-1 ring-black/5",
              case p.align do
                :left -> "ml-2"
                :right -> "-translate-x-full -ml-2"
                :center -> "-translate-x-1/2"
              end
            ]}
            style={"left: #{p.x_in_zone}%;"}
          >
            <p :if={p.label} class="text-gray-300 font-normal">{p.label}</p>
            <p class="font-semibold">
              {PlausibleWeb.StatsView.large_number_format(p.visitors)} visitor<span :if={
                p.visitors != 1
              }>s</span>
            </p>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp zone_x(frac, step) do
    zone_left = max(frac * 100 - step / 2, 0.0)
    zone_width = min(step, 100 - zone_left)

    if zone_width > 0,
      do: Float.round((frac * 100 - zone_left) / zone_width * 100, 3),
      else: 50.0
  end

  defp guess_unit([%{interval: %NaiveDateTime{}} | _]), do: :hour
  defp guess_unit([%{interval: %DateTime{}} | _]), do: :hour

  defp guess_unit([%{interval: %Date{day: 1}}, %{interval: %Date{day: 1} = d2} | _] = list) do
    if Date.diff(d2, hd(list).interval) > 20, do: :month, else: :day
  end

  defp guess_unit(_), do: :day

  defp label(nil, _, _), do: nil

  defp label(%NaiveDateTime{} = dt, :hour, tz),
    do: Calendar.strftime(local(dt, tz), "%a %-d %b, %H:00")

  defp label(%NaiveDateTime{} = dt, :minute, tz),
    do: Calendar.strftime(local(dt, tz), "%H:%M")

  defp label(%Date{} = d, :month, _), do: Calendar.strftime(d, "%B %Y")
  defp label(%Date{} = d, _, _), do: Calendar.strftime(d, "%a, %-d %b %Y")
  defp label(_, _, _), do: nil

  defp local(dt, tz) do
    with tz when is_binary(tz) <- tz,
         {:ok, utc} <- DateTime.from_naive(dt, "Etc/UTC"),
         {:ok, shifted} <- DateTime.shift_zone(utc, tz) do
      shifted
    else
      _ -> dt
    end
  end
end
