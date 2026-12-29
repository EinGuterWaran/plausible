defmodule PlausiblePlus.ChangesTest do
  use ExUnit.Case, async: true

  alias PlausiblePlus.Changes

  @date ~D[2026-12-01]
  @today ~D[2026-12-29]

  # visitors per day around @date: `before` and `later` get the distance to the change
  defp per_day(before, later) do
    Map.new(-14..27, fn i ->
      {Date.add(@date, i), if(i < 0, do: before.(i), else: later.(i))}
    end)
  end

  defp series(visitors, pages \\ %{}) do
    Map.merge(
      %{
        visitors: visitors,
        bounce_rate: %{},
        converted: nil,
        start: ~D[2026-01-01],
        native_start: ~D[2026-01-01]
      },
      Map.new(pages, fn {page, values} -> {{:page, page}, values} end)
    )
  end

  defp verdicts(series, pages \\ [], today \\ @today) do
    %{date: @date, pages: pages}
    |> Changes.effects(series, today)
    |> Map.new(&{{&1.scope, &1.metric}, &1.verdict})
  end

  # deterministic ups and downs of about 20%
  defp noisy(base), do: fn i -> round(base * (1 + 0.2 * :math.sin(i * 2.7))) end

  test "clear effects on the site" do
    assert %{{"site", "visitors"} => "up"} = verdicts(series(per_day(noisy(100), noisy(200))))
    assert %{{"site", "visitors"} => "down"} = verdicts(series(per_day(noisy(200), noisy(100))))
  end

  test "usual ups and downs are no effect" do
    assert %{{"site", "visitors"} => "flat"} = verdicts(series(per_day(noisy(100), noisy(108))))
  end

  test "one crazy day afterwards is no effect" do
    later = fn i -> if i == 3, do: 3000, else: noisy(100).(i) end
    assert %{{"site", "visitors"} => "flat"} = verdicts(series(per_day(noisy(100), later)))
  end

  test "a movement that started before the change is a trend, a jump on top of it is not" do
    falling = fn i -> round(300 * :math.pow(0.93, i)) end
    assert %{{"site", "visitors"} => "trend"} = verdicts(series(per_day(falling, falling)))

    # it stopped falling: still lower than before, but not because of the change
    assert %{{"site", "visitors"} => "trend"} =
             verdicts(series(per_day(falling, fn _ -> 300 end)))

    assert %{{"site", "visitors"} => "down"} =
             verdicts(series(per_day(falling, fn i -> round(falling.(i) * 0.2) end)))
  end

  test "a page is only credited when it moves more than the site" do
    page = per_day(noisy(20), noisy(60))

    alone = series(per_day(noisy(200), noisy(240)), %{"/p" => page})
    assert %{{"/p", "visitors"} => "up"} = verdicts(alone, ["/p"])

    together = series(per_day(noisy(200), noisy(600)), %{"/p" => page})
    assert %{{"/p", "visitors"} => "with_site"} = verdicts(together, ["/p"])
  end

  test "new pages" do
    data = series(per_day(noisy(200), noisy(200)), %{"/new" => per_day(fn _ -> 0 end, noisy(12))})
    assert %{{"/new", "visitors"} => "new"} = verdicts(data, ["/new"])
  end

  test "no verdict without enough days, data or history" do
    data = series(per_day(noisy(100), noisy(300)))
    assert %{{"site", "visitors"} => "too_early"} = verdicts(data, [], Date.add(@date, 1))
    assert %{{"site", "visitors"} => "early"} = verdicts(data, [], Date.add(@date, 5))

    assert %{{"site", "visitors"} => "low_traffic"} =
             verdicts(series(per_day(fn _ -> 1 end, fn _ -> 3 end)))

    assert %{{"site", "visitors"} => "no_history"} =
             verdicts(%{data | start: Date.add(@date, -2)})
  end

  test "a higher bounce rate is bad news" do
    rates = per_day(fn i -> 40 + rem(abs(i), 3) end, fn i -> 60 + rem(i, 3) end)
    data = %{series(per_day(noisy(100), noisy(100))) | bounce_rate: rates}

    effect =
      %{date: @date, pages: []}
      |> Changes.effects(data, @today)
      |> Enum.find(&(&1.metric == "bounce_rate"))

    assert %{verdict: "up", good: false} = effect
  end

  test "windows leave out the day itself and today, and compare whole weeks" do
    {before_days, after_days} = Changes.windows(@date, ~D[2026-01-01], Date.add(@date, 11))
    assert length(before_days) == 14
    assert length(after_days) == 7
    refute @date in before_days or @date in after_days
  end
end
