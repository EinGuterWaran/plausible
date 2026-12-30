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

  describe "conversion rate" do
    defp conversion(goals) do
      converted =
        Map.new(-14..27, fn i ->
          day = Date.add(@date, i)
          {day, goals |> Map.values() |> Enum.map(&Map.get(&1, day, 0)) |> Enum.sum()}
        end)

      data =
        per_day(fn _ -> 100 end, fn _ -> 100 end)
        |> series()
        |> Map.merge(%{converted: converted, goals: goals})

      %{date: @date, pages: []}
      |> Changes.effects(data, @today)
      |> Enum.find(&(&1.metric == "conversion_rate"))
    end

    test "more conversions of a known goal are an effect" do
      assert %{verdict: "up", good: true} =
               conversion(%{"Signup" => per_day(noisy(10), noisy(20))})
    end

    test "a goal that is only tracked since the change is none" do
      signup = per_day(noisy(10), noisy(10))
      assert conversion(%{"Signup" => signup, "Seen" => per_day(fn _ -> 0 end, noisy(40))}) == nil

      # also when it started a few days before
      seen = per_day(fn i -> if i > -4, do: 40, else: 0 end, noisy(40))
      assert conversion(%{"Signup" => signup, "Seen" => seen}) == nil
    end

    test "a handful of conversions says nothing" do
      few = per_day(fn i -> if i == -13, do: 1, else: 0 end, &rem(&1, 2))
      assert conversion(%{"Signup" => few}) == nil
    end
  end

  describe "rates on the same landing pages" do
    # `pages` are {visits before, rate before, visits after, rate after}, in percent
    defp with_landing(pages) do
      landing =
        Map.new(-14..27, fn i ->
          {Date.add(@date, i),
           for {page, {n0, r0, n1, r1}} <- pages,
               {n, r} = if(i < 0, do: {n0, r0}, else: {n1, r1}),
               n > 0,
               into: %{} do
             {page, {n, n * (r + rem(abs(i), 3)) / 100}}
           end}
        end)

      rates =
        Map.new(landing, fn {day, pages} ->
          {n, hits} =
            Enum.reduce(pages, {0, 0}, fn {_, {n, h}}, {a, b} -> {a + n, b + h} end)

          {day, hits / n * 100}
        end)

      per_day(fn _ -> 100 end, fn _ -> 100 end)
      |> series()
      |> Map.merge(%{bounce_rate: rates, landing: %{"bounce_rate" => landing}})
    end

    defp bounce(pages) do
      %{date: @date, pages: []}
      |> Changes.effects(with_landing(pages), @today)
      |> Enum.find(&(&1.metric == "bounce_rate"))
    end

    test "visitors on new pages are no change of the site" do
      assert %{verdict: "mix", good: false, same_pages: false} =
               bounce(%{"/" => {80, 2, 80, 2}, "/new" => {0, 0, 60, 80}})
    end

    test "more visits to a page that always had a high rate are no change either" do
      assert %{verdict: "mix"} = bounce(%{"/" => {80, 2, 80, 2}, "/blog" => {5, 80, 60, 80}})
    end

    test "a page that got worse is found, also when new pages hide it" do
      assert %{verdict: "up", good: false, same_pages: true, before: before, after: later} =
               bounce(%{"/" => {80, 20, 80, 50}, "/new" => {0, 0, 80, 0}})

      assert_in_delta before, 21, 0.5
      assert_in_delta later, 51, 0.5
    end

    test "without comparable pages the rate of the whole site counts" do
      assert %{verdict: "up", same_pages: false} =
               bounce(%{"/old" => {80, 20, 0, 0}, "/new" => {0, 0, 80, 60}})
    end
  end

  describe "releases" do
    defp change(day, commits) do
      %{
        from: day,
        date: day,
        title: hd(commits),
        commits: Enum.map(commits, &%{title: &1, type: nil, files: [], pages: ["/#{&1}"]}),
        quiet: [],
        pages: [],
        site_wide: false
      }
    end

    defp releases(strengths) do
      strengths
      |> Enum.map(fn {day, _} -> change(day, ["c#{day.day}"]) end)
      |> Changes.releases(fn change ->
        t = if change.from == change.date, do: strengths[change.date], else: 9.0

        [
          %{
            scope: "site",
            metric: "visitors",
            verdict: if(t >= 3, do: "up", else: "flat"),
            strength: t
          }
        ]
      end)
      |> Enum.map(&{&1.from.day, &1.date.day})
    end

    test "neighbouring days that explain a movement equally well are one release" do
      assert releases(%{
               ~D[2026-11-27] => 5.7,
               ~D[2026-11-28] => 7.0,
               ~D[2026-11-29] => 7.7,
               ~D[2026-11-30] => 6.3
             }) == [{30, 30}, {28, 29}, {27, 27}]
    end

    test "not across a gap, and at most three days" do
      assert releases(%{~D[2026-11-26] => 7.5, ~D[2026-11-28] => 7.7}) == [{28, 28}, {26, 26}]

      assert [_, _, _] =
               releases(Map.new(20..24, &{Date.new!(2026, 11, &1), 7.0 + &1 / 100}))
    end

    test "commits and pages are combined" do
      changes = [change(~D[2026-11-29], ["b"]), change(~D[2026-11-28], ["a"])]

      effects = fn _ ->
        [%{scope: "site", metric: "visitors", verdict: "up", strength: 5.0}]
      end

      assert [%{from: ~D[2026-11-28], date: ~D[2026-11-29], commits: [_, _], pages: ["/a", "/b"]}] =
               Changes.releases(changes, effects)
    end

    test "the days of a release belong to neither side" do
      {before_days, after_days} =
        Changes.windows(%{from: ~D[2026-11-28], date: @date}, ~D[2026-01-01], @today)

      assert List.last(before_days) == ~D[2026-11-27]
      assert hd(after_days) == ~D[2026-12-02]
    end
  end

  test "windows leave out the day itself and today, and compare whole weeks" do
    {before_days, after_days} = Changes.windows(@date, ~D[2026-01-01], Date.add(@date, 11))
    assert length(before_days) == 14
    assert length(after_days) == 7
    refute @date in before_days or @date in after_days
  end
end
