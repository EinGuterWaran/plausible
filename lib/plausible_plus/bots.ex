defmodule PlausiblePlus.Bots do
  @moduledoc """
  Plausible Plus: hides obvious bots from the stats of a site.

  Plausible already drops bots that say so in their user agent. What is left are browsers in
  data centers that pretend to be people. They open one page and never send anything again,
  while the script reports time on page and scrolling for people, also when they leave.

  A visit is an obvious bot when it

    * consists of exactly one pageview, without any further event (engagement included),
    * has no source (no referrer, no UTM source),
    * and is older than 30 minutes, so that nobody who just arrived is judged.

  Nothing is deleted: the visits are left out when stats are read. That works for the past as
  well. It is on for every site unless it was switched off there. Imported data has no single visits and stays as is.
  """

  import Ecto.Query

  alias Plausible.{ClickhouseRepo, Repo, Site}
  alias Plausible.Stats.{Base, Query, Time}
  alias Plausible.Stats.SQL.QueryBuilder

  @grace_minutes 30

  @doc """
  Which of the given sites hide bots. That is the default, sites can opt out.
  """
  def enabled_ids([]), do: []

  def enabled_ids(site_ids) do
    %{rows: rows} =
      Repo.query!(
        "SELECT site_id, enabled FROM plausible_plus.bot_filter WHERE site_id = ANY($1)",
        [site_ids]
      )

    choices = Map.new(rows, fn [id, enabled] -> {id, enabled} end)
    default = default()
    Enum.filter(site_ids, &Map.get(choices, &1, default))
  end

  def enabled?(%Site{id: id}), do: enabled_ids([id]) != []

  def enable(site_ids), do: save(site_ids, true)
  def disable(site_ids), do: save(site_ids, false)

  defp save(site_ids, enabled) do
    Repo.query!(
      """
      INSERT INTO plausible_plus.bot_filter (site_id, enabled) SELECT unnest($1::bigint[]), $2
      ON CONFLICT (site_id) DO UPDATE SET enabled = EXCLUDED.enabled
      """,
      [site_ids, enabled]
    )

    :ok
  end

  # off in tests: Plausible's own tests are full of visits with a single pageview
  defp default, do: Application.get_env(:plausible, :plus_hide_bots_by_default, true)

  @doc "Called when a stats query is built, for single sites and for \"All sites\"."
  def put_filter(%Query{} = query) do
    struct!(query, plus_bot_site_ids: enabled_ids(query.consolidated_site_ids || [query.site_id]))
  end

  @doc "Extra WHERE condition for the events and the sessions table."
  def where_condition(%Query{plus_bot_site_ids: []}), do: true

  def where_condition(%Query{plus_bot_site_ids: ids} = query) do
    {from, to} = Time.utc_boundaries(query)
    not_a_bot(ids, from, to)
  end

  @doc "The same for queries outside of Plausible's query builder. Sites without the filter are not touched."
  def exclude(ecto_query, site_ids, from, to) do
    case enabled_ids(site_ids) do
      [] -> ecto_query
      ids -> where(ecto_query, ^not_a_bot(ids, from, to))
    end
  end

  @doc "For raw SQL: `AND session_id NOT IN (...)`, or nothing. Uses the same time bounds as `exclude/4`."
  def exclude_sql(site_id, from, to) do
    if enabled_ids([site_id]) == [] do
      ""
    else
      """
      AND session_id NOT IN (
        SELECT session_id FROM events_v2
        WHERE site_id = #{site_id}
          AND timestamp >= toDateTime('#{format(margin(from, -1))}', 'UTC')
          AND timestamp <= toDateTime('#{format(margin(to, 1))}', 'UTC')
        GROUP BY session_id
        HAVING count() = 1 AND any(name) = 'pageview' AND any(referrer_source) = ''
          AND max(timestamp) < toDateTime('#{format(settled())}', 'UTC')
      )
      """
    end
  end

  defp not_a_bot(ids, from, to) do
    dynamic([x], x.session_id not in subquery(bot_sessions(ids, from, to)))
  end

  # A day of margin on both sides: a visit at the edge of the period can have its other events
  # outside of it.
  defp bot_sessions(ids, from, to) do
    from(e in "events_v2",
      where: e.site_id in ^ids,
      where: e.timestamp >= ^margin(from, -1) and e.timestamp <= ^margin(to, 1),
      group_by: e.session_id,
      having: fragment("count() = 1"),
      having: fragment("any(?) = 'pageview'", e.name),
      having: fragment("any(?) = ''", e.referrer_source),
      having: fragment("max(?)", e.timestamp) < ^settled(),
      select: e.session_id
    )
  end

  @doc "How many visitors of the query look like bots, whether they are hidden or not."
  def count(%Query{} = query) do
    query = struct!(query, plus_bot_site_ids: [])
    {from, to} = Time.utc_boundaries(query)
    # joined for filters on pages, goals and properties
    all = query |> Base.query_sessions() |> QueryBuilder.join_events_if_needed(query)
    bots = where(all, [s], s.session_id in subquery(bot_sessions([query.site_id], from, to)))

    [total, hidden] =
      for q <- [all, bots] do
        # outdated states of a session are cancelled by a row with sign -1
        sessions =
          from(s in q,
            group_by: [s.user_id, s.session_id],
            having: fragment("sum(?) > 0", s.sign),
            select: %{user_id: s.user_id}
          )

        ClickhouseRepo.one(from(s in subquery(sessions), select: fragment("uniq(?)", s.user_id)))
      end

    %{visitors: total, bots: hidden}
  end

  defp settled do
    NaiveDateTime.utc_now()
    |> NaiveDateTime.add(-@grace_minutes, :minute)
    |> NaiveDateTime.truncate(:second)
  end

  defp margin(%DateTime{} = time, days),
    do: time |> DateTime.shift_zone!("Etc/UTC") |> DateTime.to_naive() |> margin(days)

  defp margin(time, days),
    do: time |> NaiveDateTime.add(days, :day) |> NaiveDateTime.truncate(:second)

  defp format(naive), do: Calendar.strftime(naive, "%Y-%m-%d %H:%M:%S")
end
