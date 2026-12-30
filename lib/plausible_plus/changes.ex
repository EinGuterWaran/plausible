defmodule PlausiblePlus.Changes do
  @moduledoc """
  Plausible Plus: "What you shipped", commits next to what happened afterwards.

  Commits are grouped by day, one day is one change. For each change the days before are
  compared with the days after:

    * the whole site: visitors, bounce rate and, with custom event goals, the conversion rate
    * the pages the change touched: visitors, compared with the rest of the site. Pages that
      only move together with the whole site are not credited to the change.

  It is a before/after comparison and no experiment, so the bar for calling something an
  effect is high: 7 full days afterwards, a clear distance from the usual ups and downs
  (Welch's t of at least 3) and a change of at least 15%. When several changes in one week
  could explain the same movement of the whole site, only the strongest gets the credit.
  Neighbouring days that explain it about equally well cannot be told apart: they become one
  release, compared from before its first to after its last day.

  Bounce and conversion rate depend a lot on where visitors land. They are compared on the same
  landing pages, so new traffic to other pages does not look like a worse site ("mix").
  A movement that had already started in the days before a change is not credited to it.
  Everything else is reported as what it is: too early, not enough visitors or no clear change.
  """

  alias Plausible.Stats.{Query, QueryResult}
  alias PlausiblePlus.{Github, MainGoals}
  alias PlausiblePlus.Github.Classifier

  @before_days 14
  @min_before 6
  @min_after 7
  @max_after 14
  @min_t 3.0
  @min_change 15
  @min_daily 5
  @new_page_visitors 20
  # one query per page
  @max_pages 24
  @cluster_days 7
  # days whose t differs by less than this explain a movement equally well (1 is the noise of t)
  @close_t 1.0
  @max_release_days 3
  # landing pages compared for the rates, and the visits each needs before and after
  @landing_pages 40
  @min_landing_visits 10
  # fewer conversions on both sides together say nothing
  @min_conversions 20
  # share of the conversions that may come from goals that are tracked only since the change
  @max_new_goals 0.2

  # ---------- list ----------

  @doc "Changes between two local dates, newest first."
  def list(site, %Date{} = from, %Date{} = to) do
    days = days(site, from, to)
    changes = Enum.filter(days, &(&1.commits != []))
    quiet = days |> Enum.map(&length(&1.quiet)) |> Enum.sum()

    %{changes: with_effects(site, changes, today(site)), quiet: quiet}
  end

  defp with_effects(_site, [], _today), do: []

  defp with_effects(site, changes, today) do
    series = series(site, changes, today)
    dates = Enum.map(changes, & &1.date)

    changes
    |> releases(&effects(&1, series, today))
    |> share_credit()
    |> Enum.map(fn change ->
      Map.merge(change, %{
        headline: headline(change.effects),
        nearby:
          Enum.count(dates, fn date ->
            not within?(change, date) and
              (abs(Date.diff(date, change.date)) <= @cluster_days or
                 abs(Date.diff(date, change.from)) <= @cluster_days)
          end)
      })
    end)
  end

  defp within?(change, date),
    do: Date.compare(date, change.from) != :lt and Date.compare(date, change.date) != :gt

  @doc "Days with commits, newest first. `commits` are the notable ones, `quiet` the rest."
  def days(site, from, to) do
    site
    |> Github.commits(utc(from, site.timezone), utc(Date.add(to, 1), site.timezone))
    |> Enum.map(fn commit ->
      commit
      |> Map.merge(Classifier.classify(commit))
      |> Map.put(:local, local(commit.shipped_at, site.timezone))
    end)
    |> Enum.group_by(&NaiveDateTime.to_date(&1.local))
    |> Enum.filter(fn {date, _} ->
      Date.compare(date, from) != :lt and Date.compare(date, to) != :gt
    end)
    |> Enum.sort_by(&elem(&1, 0), {:desc, Date})
    |> Enum.map(fn {date, commits} ->
      {notable, quiet} = Enum.split_with(commits, & &1.notable)
      notable = Enum.sort_by(notable, &weight/1)

      %{
        # first day of the release, `date` is the last one
        from: date,
        date: date,
        title: if(notable == [], do: nil, else: hd(notable).title),
        commits: notable,
        # merges only repeat the commits they contain
        quiet: Enum.reject(quiet, & &1.merge),
        pages: pages(notable),
        site_wide: Enum.any?(notable, &(&1.scope == :site))
      }
    end)
  end

  defp pages(commits), do: commits |> Enum.flat_map(& &1.pages) |> Enum.uniq() |> Enum.take(6)

  # the commit that names the day: features before fixes, then the biggest change
  defp weight(commit) do
    {case commit.type do
       t when t in ["feat", "feature"] -> 0
       t when t in ["fix", "hotfix"] -> 2
       _ -> if(commit.title =~ ~r/\Afix/i, do: 2, else: 1)
     end, -length(commit.files || [])}
  end

  # ---------- effects ----------

  defp series(site, changes, today) do
    first = changes |> Enum.map(& &1.date) |> Enum.min(Date) |> Date.add(-@before_days)
    range = {first, today}
    native = native_start(site)

    pages =
      changes |> Enum.flat_map(& &1.pages) |> Enum.uniq() |> Enum.take(@max_pages)

    jobs =
      [
        {:visitors, fn -> daily(site, range, ["visitors"], [], true) end},
        {:bounce_rate, fn -> daily(site, range, ["bounce_rate"], [], true) end},
        {:converted, fn -> converted(site, range) end},
        {:goals, fn -> by_goal(site, range) end},
        {:landing, fn -> landing(site, range) end}
      ] ++
        Enum.map(pages, fn page ->
          {{:page, page}, fn -> daily(site, range, ["visitors"], [page_filter(page)], false) end}
        end)

    data =
      jobs
      |> Task.async_stream(fn {key, run} -> {key, run.()} end,
        max_concurrency: 4,
        timeout: 30_000
      )
      |> Map.new(fn {:ok, result} -> result end)

    Map.merge(data, %{start: stats_start(site) || first, native_start: native || first})
  end

  defp converted(site, range) do
    case goal_names(site) do
      [] -> nil
      names -> daily(site, range, ["visitors"], [["is", "event:goal", names]], false)
    end
  end

  defp goal_names(site),
    do: site |> MainGoals.for_site() |> Enum.map(&Plausible.Goal.display_name/1)

  # visitors per goal and day
  defp by_goal(site, {from, to}) do
    case goal_names(site) do
      [] ->
        %{}

      names ->
        site
        |> run(
          [Date.to_iso8601(from), Date.to_iso8601(to)],
          ["visitors"],
          ["time:day", "event:goal"],
          [["is", "event:goal", names]],
          false,
          10_000
        )
        |> Enum.group_by(fn {[_, goal], _} -> goal end, fn {[day, _], [n]} ->
          {to_day(day), n}
        end)
        |> Map.new(fn {goal, days} -> {goal, Map.new(days)} end)
    end
  end

  # Rates per landing page and day: `%{"bounce_rate" => %{day => %{page => {n, hits}}}}`, of n
  # visits `hits` bounced, or of n visitors `hits` converted. Imported stats do not have this.
  defp landing(site, {from, to}) do
    range = [Date.to_iso8601(from), Date.to_iso8601(to)]

    case run(site, range, ["visits"], ["visit:entry_page"], [], false, @landing_pages) do
      [] ->
        %{}

      top ->
        only = ["is", "visit:entry_page", Enum.map(top, fn {[page], _} -> page end)]

        by_page = fn metrics, filters ->
          run(
            site,
            range,
            metrics,
            ["time:day", "visit:entry_page"],
            [only | filters],
            false,
            10_000
          )
        end

        bounces =
          for {[day, page], [visits, rate]} <- by_page.(["visits", "bounce_rate"], []),
              do: {to_day(day), page, visits, visits * (rate || 0) / 100}

        conversions =
          case goal_names(site) do
            [] ->
              []

            names ->
              hits =
                Map.new(by_page.(["visitors"], [["is", "event:goal", names]]), fn {key, [n]} ->
                  {key, n}
                end)

              for {[day, page] = key, [visitors]} <- by_page.(["visitors"], []),
                  do: {to_day(day), page, visitors, Map.get(hits, key, 0)}
          end

        %{"bounce_rate" => by_day(bounces), "conversion_rate" => by_day(conversions)}
    end
  end

  defp by_day(rows) do
    Enum.group_by(rows, &elem(&1, 0), fn {_, page, n, hits} -> {page, {n, hits}} end)
    |> Map.new(fn {day, pages} -> {day, Map.new(pages)} end)
  end

  @doc false
  def effects(change, series, today) do
    page_effects =
      change.pages
      |> Enum.filter(&Map.has_key?(series, {:page, &1}))
      |> Enum.map(&page_effect(change, &1, series, today))

    site_effects =
      [
        site_effect("visitors", change, series, today),
        bounce_effect(change, series, today),
        conversion_effect(change, series, today)
      ]
      |> Enum.reject(&is_nil/1)

    page_effects ++ site_effects
  end

  defp site_effect(metric, change, series, today) do
    windows = windows(change, series.start, today)
    values = &Map.get(series.visitors, &1, 0)
    compare("site", metric, windows, values, &log(values.(&1)))
  end

  defp bounce_effect(change, series, today) do
    {before_days, after_days} = windows(change, series.start, today)
    has? = &Map.has_key?(series.bounce_rate, &1)
    busy? = &(Map.get(series.visitors, &1, 0) >= @min_daily)
    pick = fn days -> Enum.filter(days, &(has?.(&1) and busy?.(&1))) end

    "bounce_rate"
    |> rate(pick.(before_days), pick.(after_days), &series.bounce_rate[&1])
    |> on_same_pages(change, series, today)
  end

  defp conversion_effect(_change, %{converted: nil}, _today), do: nil

  defp conversion_effect(change, series, today) do
    {before_days, after_days} = windows(change, series.native_start, today)
    busy? = &(Map.get(series.visitors, &1, 0) >= @min_daily)

    if comparable_goals?(Map.get(series, :goals, %{}), before_days, after_days) do
      "conversion_rate"
      |> rate(
        Enum.filter(before_days, busy?),
        Enum.filter(after_days, busy?),
        &(Map.get(series.converted, &1, 0) / Map.get(series.visitors, &1) * 100)
      )
      |> on_same_pages(change, series, today)
    end
  end

  # A goal that was added around the change makes the rate jump, although nobody does more than
  # before. Such a goal has nothing in the first half of the days before.
  defp comparable_goals?(goals, before_days, after_days) do
    first_half = Enum.take(before_days, div(length(before_days), 2))
    count = fn days, range -> range |> Enum.map(&Map.get(days, &1, 0)) |> Enum.sum() end

    {fresh, known} =
      goals
      |> Map.values()
      |> Enum.split_with(&(count.(&1, first_half) == 0))

    total = fn goals, range -> goals |> Enum.map(&count.(&1, range)) |> Enum.sum() end
    later = total.(goals |> Map.values(), after_days)

    total.(fresh ++ known, before_days) + later >= @min_conversions and
      total.(fresh, after_days) <= later * @max_new_goals
  end

  defp page_effect(change, page, series, today) do
    windows = windows(change, series.native_start, today)
    visits = series[{:page, page}]
    values = &Map.get(visits, &1, 0)
    # share of the page against the rest of the site, so a good week for everything is no
    # success of this page
    rest = &max(Map.get(series.visitors, &1, 0) - values.(&1), 0)

    compare(page, "visitors", windows, values, fn day ->
      :math.log((values.(day) + 1) / (rest.(day) + 10))
    end)
  end

  @doc false
  # The days of the change belong to neither side, today is not over yet.
  def windows(%Date{} = date, start, today),
    do: windows(%{from: date, date: date}, start, today)

  def windows(%{date: date} = change, start, today) do
    first = Map.get(change, :from, date)

    before_days =
      for i <- @before_days..1//-1,
          day = Date.add(first, -i),
          Date.compare(day, start) != :lt,
          do: day

    available = today |> Date.diff(date) |> Kernel.-(1) |> max(0)

    # whole weeks, so weekends weigh the same on both sides
    count =
      cond do
        available >= @max_after -> @max_after
        available >= @min_after -> @min_after
        true -> available
      end

    after_days = for i <- 1..count//1, do: Date.add(date, i)

    before_days =
      if count < @min_after do
        weekdays = Enum.map(after_days, &Date.day_of_week/1)
        same = Enum.filter(before_days, &(Date.day_of_week(&1) in weekdays))
        if same == [], do: before_days, else: same
      else
        before_days
      end

    {before_days, after_days}
  end

  defp compare(scope, metric, {before_days, after_days}, values, signal) do
    before_values = Enum.map(before_days, values)
    after_values = Enum.map(after_days, values)
    was = mean(before_values)
    now = mean(after_values)
    change = if was > 0, do: round((now - was) / was * 100)
    t = welch(Enum.map(before_days, signal), Enum.map(after_days, signal))
    raw_t = welch(Enum.map(before_values, &log/1), Enum.map(after_values, &log/1))
    days = length(after_days)

    verdict =
      cond do
        days < 3 ->
          "too_early"

        scope != "site" and length(before_days) >= @min_before and Enum.sum(before_values) == 0 and
            Enum.sum(after_values) >= @new_page_visitors ->
          "new"

        length(before_days) < @min_before and days >= @min_after ->
          "no_history"

        max(was, now) < @min_daily ->
          "low_traffic"

        days < @min_after ->
          "early"

        abs(raw_t) < @min_t or abs(change || 0) < @min_change ->
          "flat"

        abs(t) < @min_t or t * raw_t < 0 ->
          "with_site"

        trend?(Enum.map(before_values, &log/1), Enum.map(after_values, &log/1)) ->
          "trend"

        now > was ->
          "up"

        true ->
          "down"
      end

    effect(scope, metric, was, now, change, verdict, days, t)
  end

  defp rate(metric, before_days, after_days, value) do
    before_values = Enum.map(before_days, value)
    after_values = Enum.map(after_days, value)
    was = mean(before_values)
    now = mean(after_values)
    change = if was > 0, do: round((now - was) / was * 100)
    t = welch(before_values, after_values)

    # both rates need busy days, everything else would be noise
    verdict =
      cond do
        length(before_days) < @min_before or length(after_days) < @min_after -> nil
        abs(t) < @min_t or not clear?(change, now) -> "flat"
        trend?(before_values, after_values) -> "trend"
        now > was -> "up"
        true -> "down"
      end

    if verdict, do: effect("site", metric, was, now, change, verdict, length(after_days), t)
  end

  # from 0% there is no change in percent
  defp clear?(nil, now), do: now > 0
  defp clear?(change, _now), do: abs(change) >= @min_change

  # The rate of the whole site also moves when visitors land on other pages than before. So the
  # same landing pages are compared: every day has the rate it would have if each page had kept
  # its rate from before, what counts is the distance to that. Only pages with visits on both
  # sides take part. Without enough of them the rate of the whole site has to do.
  defp on_same_pages(nil, _change, _series, _today), do: nil

  defp on_same_pages(effect, change, series, today) do
    days = get_in(series, [Access.key(:landing, %{}), effect.metric]) || %{}
    {before_days, after_days} = windows(change, series.native_start, today)
    was = sum_pages(days, before_days)
    now = sum_pages(days, after_days)

    usual =
      for {page, {n, hits}} <- was,
          {later, _} = Map.get(now, page, {0, 0}),
          n >= @min_landing_visits and later >= @min_landing_visits,
          into: %{},
          do: {page, hits / n}

    {expected_before, distance_before} = distances(days, before_days, usual)
    {expected_after, distance_after} = distances(days, after_days, usual)

    if length(expected_before) < @min_before or length(expected_after) < @min_after do
      effect
    else
      was = mean(expected_after)
      now = was + mean(distance_after) - mean(distance_before)
      change = if was > 0, do: round((now - was) / was * 100)
      t = welch(distance_before, distance_after)

      cond do
        abs(t) >= @min_t and clear?(change, now) ->
          verdict =
            cond do
              trend?(distance_before, distance_after) -> "trend"
              now > was -> "up"
              true -> "down"
            end

          "site"
          |> effect(effect.metric, was, now, change, verdict, effect.days, t)
          |> Map.put(:same_pages, true)

        effect.verdict in ["up", "down"] ->
          %{effect | verdict: "mix", good: false}

        true ->
          effect
      end
    end
  end

  defp sum_pages(days, range) do
    for day <- range, {page, {n, hits}} <- Map.get(days, day, %{}), reduce: %{} do
      acc -> Map.update(acc, page, {n, hits}, fn {a, b} -> {a + n, b + hits} end)
    end
  end

  # per day with enough visits: the expected rate, and how far the real one is from it
  defp distances(days, range, usual) do
    for day <- range,
        pages = days |> Map.get(day, %{}) |> Map.take(Map.keys(usual)),
        n = pages |> Enum.map(fn {_, {n, _}} -> n end) |> Enum.sum(),
        n >= @min_daily do
      hits = pages |> Enum.map(fn {_, {_, hits}} -> hits end) |> Enum.sum()
      expected = pages |> Enum.map(fn {page, {n, _}} -> n * usual[page] end) |> Enum.sum()
      {expected / n * 100, (hits - expected) / n * 100}
    end
    |> Enum.unzip()
  end

  # Was the number already moving in this direction before the change, and did it afterwards go
  # no further than that movement would have taken it anyway?
  defp trend?(before_values, _after) when length(before_values) < 8, do: false

  defp trend?(before_values, after_values) do
    {older, recent} = Enum.split(before_values, div(length(before_values), 2))
    earlier = mean(recent) - mean(older)
    total = mean(after_values) - mean(before_values)
    later = mean(after_values) - mean(recent)

    # distance between the middle of the periods, the change day lies between the last two
    step = length(before_values) / 2
    distance = (length(recent) + length(after_values)) / 2 + 1

    abs(welch(older, recent)) >= @min_t and earlier * total > 0 and
      abs(later) <= abs(earlier) * distance / step * 1.2
  end

  defp effect(scope, metric, was, now, change, verdict, days, t) do
    %{
      scope: scope,
      metric: metric,
      before: Float.round(was / 1, 1),
      after: Float.round(now / 1, 1),
      change: change,
      verdict: verdict,
      # a lower bounce rate is good news
      good: verdict == "new" or verdict == if(metric == "bounce_rate", do: "down", else: "up"),
      days: days,
      strength: Float.round(abs(t) / 1, 2),
      shared_with: nil,
      # a rate compared on the same landing pages instead of the whole site
      same_pages: false
    }
  end

  # Neighbouring days that explain the same movement of the site about equally well become one
  # release. The effect is calculated again, the days in between belong to neither side.
  @doc false
  def releases(changes, effects) do
    changes = Enum.map(changes, &Map.put(&1, :effects, effects.(&1)))
    by_date = Map.new(changes, &{&1.date, &1})

    groups =
      changes
      |> claims()
      |> Enum.sort_by(& &1.strength, :desc)
      |> Enum.reduce({[], []}, fn claim, {owners, groups} ->
        if taken?(owners, claim) do
          {owners, groups}
        else
          group = neighbours(claim, by_date)
          free? = Enum.all?(group, &(&1 not in List.flatten(groups)))
          {[claim | owners], if(length(group) > 1 and free?, do: [group | groups], else: groups)}
        end
      end)
      |> elem(1)

    merged =
      for group <- groups do
        change = group |> Enum.map(&by_date[&1]) |> merge()
        Map.put(change, :effects, effects.(change))
      end

    grouped = List.flatten(groups)

    changes
    |> Enum.reject(&(&1.date in grouped))
    |> Enum.concat(merged)
    |> Enum.sort_by(& &1.date, {:desc, Date})
  end

  defp neighbours(claim, by_date) do
    close = fn date ->
      Enum.any?(
        (by_date[date] || %{effects: []}).effects,
        &(&1.scope == "site" and {&1.metric, &1.verdict} == claim.key and
            claim.strength - &1.strength < @close_t)
      )
    end

    walk = fn step ->
      Stream.iterate(Date.add(claim.date, step), &Date.add(&1, step))
      |> Enum.take_while(close)
    end

    # the days closest to the strongest one
    [claim.date | walk.(-1) ++ walk.(1)]
    |> Enum.sort_by(&abs(Date.diff(&1, claim.date)))
    |> Enum.take(@max_release_days)
    |> Enum.sort(Date)
  end

  defp merge(changes) do
    commits = changes |> Enum.flat_map(& &1.commits) |> Enum.sort_by(&weight/1)

    %{
      from: hd(changes).date,
      date: List.last(changes).date,
      title: hd(commits).title,
      commits: commits,
      quiet: Enum.flat_map(changes, & &1.quiet),
      pages: pages(commits),
      site_wide: Enum.any?(changes, & &1.site_wide)
    }
  end

  # what each change would like to be credited for
  defp claims(changes) do
    for change <- changes,
        effect <- change.effects,
        effect.scope == "site" and effect.verdict in ["up", "down"],
        do: %{
          date: change.date,
          key: {effect.metric, effect.verdict},
          strength: effect.strength
        }
  end

  defp taken?(owners, claim) do
    Enum.any?(
      owners,
      &(&1.key == claim.key and abs(Date.diff(&1.date, claim.date)) <= @cluster_days)
    )
  end

  # Several changes within a week that all claim the same movement of the whole site: the one
  # with the clearest before/after keeps it, the others point to it.
  defp share_credit(changes) do
    owners =
      changes
      |> claims()
      |> Enum.sort_by(& &1.strength, :desc)
      |> Enum.reduce([], fn claim, owners ->
        if taken?(owners, claim), do: owners, else: [claim | owners]
      end)

    Enum.map(changes, fn change ->
      Map.update!(change, :effects, fn effects ->
        Enum.map(effects, &credit(&1, change.date, owners))
      end)
    end)
  end

  defp credit(%{scope: "site", verdict: verdict} = effect, date, owners)
       when verdict in ["up", "down"] do
    owner =
      owners
      |> Enum.filter(&(&1.key == {effect.metric, verdict}))
      |> Enum.min_by(&abs(Date.diff(&1.date, date)))

    if owner.date == date,
      do: effect,
      else: %{effect | verdict: "shared", shared_with: owner.date}
  end

  defp credit(effect, _date, _owners), do: effect

  # The one effect a row in the list shows. Pages first: what happened on the page that was
  # changed says more than what happened to the whole site.
  defp headline(effects) do
    order = %{
      "up" => 0,
      "down" => 0,
      "new" => 0,
      "early" => 2,
      "too_early" => 2,
      "shared" => 3,
      "trend" => 3,
      "mix" => 3
    }

    Enum.min_by(
      effects,
      fn e ->
        {Map.get(order, e.verdict, 4), if(e.scope == "site", do: 1, else: 0), -e.strength}
      end,
      fn -> nil end
    )
  end

  # ---------- one change ----------

  @doc "Daily numbers around one change, and which sources and pages moved."
  def details(site, %Date{} = date) do
    today = today(site)

    # in the context of its neighbours, so list and details agree
    reach = @cluster_days + @max_release_days
    near = days(site, Date.add(date, -reach), Date.add(date, reach))
    near = Enum.filter(near, &(&1.commits != []))

    case site |> with_effects(near, today) |> Enum.find(&within?(&1, date)) do
      nil ->
        nil

      change ->
        from =
          Enum.max([Date.add(change.from, -@before_days), stats_start(site) || change.from], Date)

        to = Enum.min([Date.add(change.date, @max_after), today], Date)
        series = series(site, [change], today)
        range = from |> Date.range(to) |> Enum.to_list()

        change
        |> Map.put(:today, today)
        |> Map.put(:series, %{
          dates: range,
          site: Enum.map(range, &Map.get(series.visitors, &1, 0)),
          pages:
            for page <- change.pages, data = series[{:page, page}] do
              %{page: page, values: Enum.map(range, &Map.get(data, &1, 0))}
            end
        })
        |> Map.put(:sources, shifts(site, change, today, "visit:source"))
        |> Map.put(:top_pages, shifts(site, change, today, "event:page"))
    end
  end

  # Visitors per day before and after, for the values that moved most
  defp shifts(site, change, today, dimension) do
    {before_days, after_days} = windows(change, native_start(site) || change.from, today)

    if length(before_days) < 3 or length(after_days) < 3 do
      []
    else
      was = breakdown(site, before_days, dimension)
      now = breakdown(site, after_days, dimension)
      per_day = fn map, key, days -> Float.round(Map.get(map, key, 0) / length(days), 1) end

      (Map.keys(was) ++ Map.keys(now))
      |> Enum.uniq()
      |> Enum.map(fn key ->
        b = per_day.(was, key, before_days)
        a = per_day.(now, key, after_days)
        %{name: key, before: b, after: a, diff: Float.round(a - b, 1)}
      end)
      |> Enum.filter(&(abs(&1.diff) >= 1))
      |> Enum.sort_by(&(-abs(&1.diff)))
      |> Enum.take(5)
    end
  end

  defp breakdown(site, days, dimension) do
    range = [Date.to_iso8601(Enum.min(days, Date)), Date.to_iso8601(Enum.max(days, Date))]

    # with an early result only some weekdays are compared
    filters =
      if length(days) <= Date.diff(Enum.max(days, Date), Enum.min(days, Date)), do: :sparse

    if filters == :sparse do
      days
      |> Enum.map(fn day ->
        run(
          site,
          [Date.to_iso8601(day), Date.to_iso8601(day)],
          ["visitors"],
          [dimension],
          [],
          false
        )
      end)
      |> Enum.reduce(%{}, fn rows, acc ->
        Enum.reduce(rows, acc, fn {[key], [n]}, acc -> Map.update(acc, key, n, &(&1 + n)) end)
      end)
    else
      site
      |> run(range, ["visitors"], [dimension], [], false)
      |> Map.new(fn {[key], [n]} -> {key, n} end)
    end
  end

  # ---------- helpers ----------

  defp daily(site, {from, to}, metrics, filters, imports?) do
    site
    |> run([Date.to_iso8601(from), Date.to_iso8601(to)], metrics, ["time:day"], filters, imports?)
    |> Enum.reject(fn {_, [value]} -> is_nil(value) end)
    |> Map.new(fn {[day], [value]} -> {to_day(day), value} end)
  end

  defp to_day(day), do: day |> String.slice(0, 10) |> Date.from_iso8601!()

  defp run(site, range, metrics, dimensions, filters, imports?, limit \\ 1000) do
    params = %{
      "site_id" => site.domain,
      "metrics" => metrics,
      "date_range" => range,
      "dimensions" => dimensions,
      # the default order (time, then metric) fails for rates of sites with imported stats
      "order_by" => if(hd(dimensions) == "time:day", do: [["time:day", "asc"]]),
      "filters" => filters,
      "include" => %{"imports" => imports?},
      "pagination" => %{"limit" => limit}
    }

    params = Map.reject(params, fn {_, value} -> is_nil(value) end)
    {:ok, query} = Query.parse_and_build(site, params)
    %QueryResult{results: results} = Plausible.Stats.query(site, query)
    Enum.map(results, &{&1.dimensions, &1.metrics})
  end

  defp page_filter(page),
    do: ["matches", "event:page", [Plausible.Stats.Filters.Utils.page_regex(page)]]

  def today(site), do: site.timezone |> DateTime.now!() |> DateTime.to_date()

  defp stats_start(site), do: Plausible.Sites.stats_start_date(site)

  defp native_start(site) do
    # the first day is usually incomplete
    site.native_stats_start_at &&
      site.native_stats_start_at |> local(site.timezone) |> NaiveDateTime.to_date() |> Date.add(1)
  end

  defp local(naive, timezone) do
    naive
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.shift_zone!(timezone)
    |> DateTime.to_naive()
  end

  defp utc(date, timezone) do
    date
    |> NaiveDateTime.new!(~T[00:00:00])
    |> DateTime.from_naive(timezone)
    |> case do
      {:ok, dt} -> dt
      {:ambiguous, dt, _} -> dt
      {:gap, _, dt} -> dt
    end
    |> DateTime.shift_zone!("Etc/UTC")
    |> DateTime.to_naive()
  end

  defp log(count), do: :math.log(count + 1)

  defp mean([]), do: 0.0
  defp mean(list), do: Enum.sum(list) / length(list)

  @doc false
  def welch(a, b) when length(a) < 2 or length(b) < 2, do: 0.0

  def welch(a, b) do
    # the floor keeps perfectly even days from turning tiny differences into certainty
    error = :math.sqrt(variance(a) / length(a) + variance(b) / length(b))
    difference = mean(b) - mean(a)
    if difference == 0, do: 0.0, else: difference / max(error, 0.01)
  end

  defp variance(list) do
    m = mean(list)
    Enum.sum(Enum.map(list, &((&1 - m) * (&1 - m)))) / (length(list) - 1)
  end
end
