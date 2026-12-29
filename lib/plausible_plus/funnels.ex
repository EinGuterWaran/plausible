defmodule PlausiblePlus.Funnels do
  @moduledoc """
  Plausible Plus: funnels for the Community Edition, computed from the raw events in ClickHouse.

  * sequential mode uses ClickHouse's `windowFunnel` (other events between steps allowed)
  * strict mode walks the ordered events of each visit/visitor, because `windowFunnel`'s
    'strict_order' ignores events that match no step
  """
  import Ecto.Query

  alias Plausible.{ClickhouseRepo, Repo}
  alias PlausiblePlus.Funnel

  # ---------- CRUD ----------

  def list(site) do
    from(f in Funnel, where: f.site_id == ^site.id, order_by: [asc: f.name]) |> Repo.all()
  end

  @doc "Shape the dashboard expects in `data-funnels`"
  def list_for_dashboard(site) do
    site |> list() |> Enum.map(&%{id: &1.id, name: &1.name, steps_count: length(&1.steps)})
  end

  def get(site, id) do
    Repo.get_by(Funnel, site_id: site.id, id: id)
  end

  def create(site, attrs) do
    %Funnel{}
    |> Funnel.changeset(Map.put(attrs, "site_id", site.id))
    |> validate_goals(site)
    |> Repo.insert()
  end

  def update(site, %Funnel{} = funnel, attrs) do
    funnel
    |> Funnel.changeset(Map.put(attrs, "site_id", site.id))
    |> validate_goals(site)
    |> Repo.update()
  end

  def delete(site, id) do
    from(f in Funnel, where: f.site_id == ^site.id and f.id == ^id) |> Repo.delete_all()
    :ok
  end

  defp validate_goals(changeset, site) do
    Ecto.Changeset.validate_change(changeset, :steps, fn :steps, steps ->
      goal_ids = for %{"goal_id" => id} <- steps, do: id

      existing =
        from(g in Plausible.Goal,
          where: g.site_id == ^site.id and g.id in ^goal_ids,
          select: g.id
        )
        |> Repo.all()

      if Enum.all?(goal_ids, &(&1 in existing)),
        do: [],
        else: [steps: "a step refers to a goal that does not exist"]
    end)
  end

  # ---------- Computation ----------

  @doc """
  Runs a funnel for a site and a date range (UTC `DateTime`s, inclusive).
  Returns the numbers per step.
  """
  def run(site, %Funnel{} = funnel, %DateTime{} = from, %DateTime{} = to) do
    goals = Plausible.Goals.for_site(site) |> Map.new(&{&1.id, &1})
    {steps, params} = resolve_steps(funnel.steps, goals)

    base_params = [site.id, format_dt(from), format_dt(to)]
    # step parameters start after the three base parameters
    {conditions, params} = number_params(steps, params, length(base_params))

    group_key = if funnel.scope == "visitor", do: "user_id", else: "session_id"

    window =
      if funnel.scope == "visitor", do: DateTime.diff(to, from) + 1, else: 86_400

    {level_expr, extra_where} =
      if funnel.mode == "strict" do
        scroll? = Enum.any?(steps, & &1.scroll)
        tuple = "(timestamp, " <> Enum.map_join(conditions, ", ", &"toUInt8(#{&1})") <> ")"
        nested = strict_nested(1, length(conditions))

        {"(arraySort(x -> tupleElement(x, 1), groupArray(#{tuple})) AS ev, arrayMax(arrayMap(i -> #{nested}, arrayEnumerate(ev)))).2",
         if(scroll?, do: "", else: "AND name != 'engagement'")}
      else
        {"windowFunnel(#{window})(timestamp, #{Enum.join(conditions, ", ")})", ""}
      end

    sql = """
    SELECT level, count() AS n FROM (
      SELECT #{group_key}, #{level_expr} AS level
      FROM events_v2
      WHERE site_id = {$0:UInt64}
        AND timestamp >= toDateTime({$1:String}, 'UTC') AND timestamp <= toDateTime({$2:String}, 'UTC')
        #{extra_where}
        #{PlausiblePlus.Bots.exclude_sql(site.id, from, to)}
      GROUP BY #{group_key}
    ) WHERE level > 0 GROUP BY level ORDER BY level
    """

    {:ok, %{rows: rows}} = ClickhouseRepo.query(sql, base_params ++ params)
    counts = Map.new(rows, fn [level, n] -> {level, n} end)

    reached =
      for i <- 1..length(steps) do
        counts
        |> Enum.filter(fn {level, _} -> level >= i end)
        |> Enum.map(&elem(&1, 1))
        |> Enum.sum()
      end

    entered = List.first(reached) || 0
    converted = List.last(reached) || 0

    %{
      name: funnel.name,
      scope: funnel.scope,
      mode: funnel.mode,
      unit: if(funnel.scope == "visitor", do: "visitors", else: "visits"),
      entered: entered,
      converted: converted,
      conversion_rate: pct(converted, entered),
      steps:
        steps
        |> Enum.zip(reached)
        |> Enum.with_index()
        |> Enum.map(fn {{step, count}, i} ->
          prev = if i == 0, do: count, else: Enum.at(reached, i - 1)

          %{
            label: step.label,
            count: count,
            conversion_rate: pct(count, entered),
            conversion_rate_step: pct(count, prev),
            dropoff: prev - count,
            dropoff_rate: if(i == 0, do: 0.0, else: pct(prev - count, prev)),
            warning: step.warning
          }
        end)
    }
  end

  defp pct(_a, 0), do: 0.0
  defp pct(a, b), do: Float.round(a / b * 100, 2)

  defp format_dt(dt),
    do: dt |> DateTime.shift_zone!("Etc/UTC") |> Calendar.strftime("%Y-%m-%d %H:%M:%S")

  # nested(k): length of the consecutive match starting at event i with step k
  defp strict_nested(k, n) when k > n, do: "0"

  defp strict_nested(k, n),
    do: "if(tupleElement(ev[i + #{k - 1}], #{k + 1}) = 1, 1 + #{strict_nested(k + 1, n)}, 0)"

  # Each step becomes a SQL condition with placeholders %{0}, %{1}, ... (numbered later)
  defp resolve_steps(steps, goals) do
    {resolved, params} =
      Enum.map_reduce(steps, [], fn step, params -> resolve_step(step, goals, params) end)

    {resolved, params}
  end

  defp resolve_step(%{"goal_id" => id}, goals, params) do
    case Map.get(goals, id) do
      nil ->
        {%{
           label: "Deleted goal ##{id}",
           condition: "0",
           scroll: false,
           warning: "This goal no longer exists"
         }, params}

      %{page_path: path, scroll_threshold: threshold} = goal
      when is_binary(path) and threshold > -1 ->
        {%{
           label: Plausible.Goal.display_name(goal),
           condition:
             "(name = 'engagement' AND scroll_depth >= ?UInt8? AND scroll_depth <= 100 AND match(pathname, ?String?))",
           scroll: true,
           warning: nil
         }, params ++ [threshold, page_regex(path)]}

      %{page_path: path} = goal when is_binary(path) ->
        {%{
           label: Plausible.Goal.display_name(goal),
           condition: "(name = 'pageview' AND match(pathname, ?String?))",
           scroll: false,
           warning: nil
         }, params ++ [page_regex(path)]}

      %{event_name: event} = goal ->
        props = goal.custom_props || %{}

        prop_sql =
          Enum.map_join(props, "", fn _ ->
            " AND `meta.value`[indexOf(`meta.key`, ?String?)] = ?String?"
          end)

        prop_params = Enum.flat_map(props, fn {k, v} -> [k, to_string(v)] end)

        {%{
           label: Plausible.Goal.display_name(goal),
           condition: "(name = ?String?#{prop_sql})",
           scroll: false,
           warning: nil
         }, params ++ [event | prop_params]}
    end
  end

  defp resolve_step(%{"type" => "page", "path" => path} = step, _goals, params) do
    path = if String.starts_with?(path, "/"), do: path, else: "/" <> path

    {%{
       label: step["label"] || "Visit #{path}",
       condition: "(name = 'pageview' AND match(pathname, ?String?))",
       scroll: false,
       warning: nil
     }, params ++ [page_regex(path)]}
  end

  defp resolve_step(%{"type" => "event", "name" => name} = step, _goals, params) do
    {%{label: step["label"] || name, condition: "(name = ?String?)", scroll: false, warning: nil},
     params ++ [name]}
  end

  # Replaces the ?Type? markers with numbered ClickHouse placeholders {$N:Type}
  defp number_params(steps, params, offset) do
    {conditions, _} =
      Enum.map_reduce(steps, offset, fn step, n ->
        parts = String.split(step.condition, ~r/\?(\w+)\?/, include_captures: true)

        Enum.reduce(parts, {"", n}, fn part, {acc, i} ->
          case Regex.run(~r/^\?(\w+)\?$/, part) do
            [_, type] -> {acc <> "{$#{i}:#{type}}", i + 1}
            nil -> {acc <> part, i}
          end
        end)
        |> then(fn {sql, i} -> {sql, i} end)
      end)

    {conditions, params}
  end

  defp page_regex(path), do: Plausible.Stats.Filters.Utils.page_regex(path)
end
