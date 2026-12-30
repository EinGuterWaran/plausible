defmodule PlausiblePlus.Mcp do
  @moduledoc """
  Plausible Plus: tools for the MCP server (Claude access).

  Every tool runs as the user who owns the API key and only sees that user's sites.
  Everything is read-only, except `save_funnel`.
  """
  alias Plausible.Stats.{Query, QueryError}
  alias PlausiblePlus.{Funnel, Funnels, Revenue}

  @date_range_doc ~s(Plausible date range: "day", "7d", "28d", "30d", "91d", "month", "6mo", "12mo", "year", "all" or ["2026-11-01", "2026-11-29"])

  @step_schema %{
    "type" => "object",
    "description" =>
      ~s|A step: {"goal_id": 12} for an existing goal, {"type": "page", "path": "/pricing"} (wildcards * and ** allowed) or {"type": "event", "name": "Signup"}|,
    "properties" => %{
      "goal_id" => %{"type" => "integer"},
      "type" => %{"type" => "string", "enum" => ["page", "event"]},
      "path" => %{"type" => "string"},
      "name" => %{"type" => "string"},
      "label" => %{"type" => "string"}
    }
  }

  def instructions do
    "Access to Plausible Analytics (self-hosted, with Plausible Plus). Start with list_sites. " <>
      "Use overview_all_sites for a portfolio view, query_stats for anything detailed (it is the Plausible Stats API v2), " <>
      "run_funnel for conversion funnels, revenue for tracked revenue and list_changes for what was shipped and whether it moved the numbers. " <>
      "Sites can hide obvious bots (switch in the dashboard), their numbers then leave them out, except for imported data. " <>
      "Visitors are unique per site, visits are sessions, bounce_rate is in percent, visit_duration in seconds."
  end

  def tools do
    [
      tool(
        "list_sites",
        "All websites you can access in Plausible, with domain, timezone and labels (groups the user made, e.g. one per business).",
        %{}
      ),
      tool(
        "overview_all_sites",
        "Visitors, visits, pageviews, bounce rate and visit duration for every site and in total, with the change against the previous period of the same length.",
        %{
          "date_range" => %{
            "type" => "string",
            "enum" => ["day", "7d", "30d", "month"],
            "default" => "30d"
          }
        }
      ),
      tool(
        "query_stats",
        "Runs a Plausible Stats API v2 query for one site. " <>
          "Metrics: visitors, visits, pageviews, views_per_visit, bounce_rate, visit_duration, events, scroll_depth, percentage, conversion_rate, group_conversion_rate, time_on_page. " <>
          "Dimensions: event:page, event:goal, event:hostname, event:props:<name>, visit:entry_page, visit:exit_page, visit:source, visit:referrer, visit:channel, visit:utm_source, visit:utm_medium, visit:utm_campaign, visit:utm_content, visit:utm_term, visit:device, visit:browser, visit:os, visit:country_name, visit:region_name, visit:city_name, time, time:hour, time:day, time:week, time:month. " <>
          ~s(Filters, e.g. [["is", "visit:country_name", ["Germany"]]], [["contains", "event:page", ["/blog"]]], combine with ["and", [...]] or ["or", [...]].),
        %{
          "site" => %{"type" => "string", "description" => "Domain"},
          "metrics" => %{"type" => "array", "items" => %{"type" => "string"}},
          "date_range" => %{"description" => @date_range_doc, "default" => "30d"},
          "dimensions" => %{"type" => "array", "items" => %{"type" => "string"}},
          "filters" => %{"type" => "array"},
          "order_by" => %{"type" => "array"},
          "include_imports" => %{"type" => "boolean", "default" => true},
          "limit" => %{"type" => "integer", "default" => 100}
        },
        ["site", "metrics"]
      ),
      tool(
        "current_visitors",
        "People on the site right now (last 5 minutes). Without site: all sites.",
        %{
          "site" => %{"type" => "string"}
        }
      ),
      tool(
        "list_changes",
        "What was shipped (GitHub commits per day, only sites with a connected repository) and what happened afterwards: " <>
          "visitors, bounce rate and conversion rate of the site and visitors of the changed pages, before vs. after. " <>
          "Verdicts: up, down and new are clear effects; flat = no clear change; with_site = the page only moved with the whole site; trend = the number was already moving this way before the change; " <>
          "mix = the rate only moved because visitors landed on other pages, on the same landing pages it did not; " <>
          "shared = another change within a week explains it better (see shared_with); early and too_early = fewer than 7 full days; " <>
          "from before date = days that cannot be told apart, taken as one release; same_pages = the rate is compared on the same landing pages; " <>
          "low_traffic and no_history = not enough data. It is a before/after comparison, not proof of cause.",
        %{
          "site" => %{"type" => "string", "description" => "Domain"},
          "from" => %{"type" => "string", "description" => "YYYY-MM-DD, default 30 days ago"},
          "to" => %{"type" => "string", "description" => "YYYY-MM-DD, default today"}
        },
        ["site"]
      ),
      tool(
        "list_goals",
        "Goals of a site (page goals and custom event goals). main = marked to count for the conversion rate in list_changes; without any, all custom events count except 404.",
        %{"site" => %{"type" => "string"}},
        ["site"]
      ),
      tool(
        "set_main_goals",
        "Sets which goals count for the conversion rate in list_changes and \"What you shipped\" (the stars in Site settings → Goals). Replaces the current choice, an empty list goes back to the default. Needs editor access. Only change it when the user asks for it.",
        %{
          "site" => %{"type" => "string"},
          "goals" => %{
            "type" => "array",
            "items" => %{"type" => "string"},
            "maxItems" => 50,
            "description" => "Goal names as in list_goals"
          }
        },
        ["site", "goals"]
      ),
      tool("list_funnels", "Saved funnels of a site.", %{"site" => %{"type" => "string"}}, [
        "site"
      ]),
      tool(
        "run_funnel",
        "Computes a conversion funnel. Pass funnel_id of a saved funnel, or steps for an ad-hoc funnel. " <>
          ~s|scope "session" = all steps in one visit (default), "visitor" = steps may span visits. | <>
          ~s|mode "sequential" = other activity between steps allowed (default), "strict" = steps directly in a row.|,
        %{
          "site" => %{"type" => "string"},
          "funnel_id" => %{"type" => "integer"},
          "steps" => %{
            "type" => "array",
            "items" => @step_schema,
            "minItems" => 2,
            "maxItems" => 8
          },
          "scope" => %{"type" => "string", "enum" => ["session", "visitor"]},
          "mode" => %{"type" => "string", "enum" => ["sequential", "strict"]},
          "date_range" => %{"description" => @date_range_doc, "default" => "30d"}
        },
        ["site"]
      ),
      tool(
        "save_funnel",
        "Creates a saved funnel (shown in the dashboard's Funnels tab). Only writes the funnel definition.",
        %{
          "site" => %{"type" => "string"},
          "name" => %{"type" => "string"},
          "steps" => %{
            "type" => "array",
            "items" => @step_schema,
            "minItems" => 2,
            "maxItems" => 8
          },
          "scope" => %{
            "type" => "string",
            "enum" => ["session", "visitor"],
            "default" => "session"
          },
          "mode" => %{
            "type" => "string",
            "enum" => ["sequential", "strict"],
            "default" => "sequential"
          }
        },
        ["site", "name", "steps"]
      ),
      tool(
        "revenue",
        "Tracked revenue of a site, totals per currency and a breakdown by goal, source, channel, utm_campaign, page or country.",
        %{
          "site" => %{"type" => "string"},
          "date_range" => %{"description" => @date_range_doc, "default" => "30d"},
          "breakdown" => %{
            "type" => "string",
            "enum" => Revenue.breakdowns(),
            "default" => "goal"
          }
        },
        ["site"]
      ),
      tool(
        "list_annotations",
        "Annotations of a site: short notes on a date shown in the dashboard graph (launches, campaigns, outages). Use them to explain changes in traffic.",
        %{
          "site" => %{"type" => "string"},
          "from" => %{"type" => "string", "description" => "YYYY-MM-DD, optional"},
          "to" => %{"type" => "string", "description" => "YYYY-MM-DD, optional"}
        },
        ["site"]
      ),
      tool(
        "add_annotation",
        "Adds an annotation (a note on a date) to a site's dashboard graph. Needs editor access. Only add one when the user asks for it.",
        %{
          "site" => %{"type" => "string"},
          "date" => %{"type" => "string", "description" => "YYYY-MM-DD"},
          "text" => %{"type" => "string", "maxLength" => 280}
        },
        ["site", "date", "text"]
      ),
      tool(
        "post_to_slack",
        "Posts a message as the Plausible bot into the Slack channel connected in Team settings → Alerts (e.g. a weekly digest). Slack mrkdwn is supported. Needs owner or admin access to the team. Only post when the user's instructions say so.",
        %{
          "text" => %{"type" => "string", "maxLength" => 3500},
          "team" => %{
            "type" => "string",
            "description" =>
              "Team name, only needed if more than one of your teams has Slack connected"
          }
        },
        ["text"]
      )
    ]
  end

  defp tool(name, description, properties, required \\ []) do
    %{
      "name" => name,
      "description" => description,
      "inputSchema" => %{"type" => "object", "properties" => properties, "required" => required},
      "annotations" => %{"readOnlyHint" => name != "save_funnel"}
    }
  end

  # ---------- Calls ----------

  def call(user, "list_sites", _args) do
    sites = sites(user)
    labels = labels_by_site(sites)

    {:ok,
     Enum.map(
       sites,
       &%{domain: &1.domain, timezone: &1.timezone, labels: Map.get(labels, &1.id, [])}
     )}
  end

  def call(user, "overview_all_sites", args) do
    period = Map.get(args, "date_range", "30d")
    sites = sites(user)
    labels = labels_by_site(sites)

    per_site =
      Enum.map(sites, fn site ->
        stats = PlausibleWeb.Plus.Live.AllSites.compute([site], period)

        %{
          site: site.domain,
          labels: Map.get(labels, site.id, []),
          current: stats.current,
          change_percent: stats.change
        }
      end)
      |> Enum.sort_by(& &1.current.visitors, :desc)

    totals =
      if sites == [],
        do: nil,
        else: Map.delete(PlausibleWeb.Plus.Live.AllSites.compute(sites, period), :series)

    {:ok, %{date_range: period, totals: totals, sites: per_site}}
  end

  def call(user, "query_stats", args) do
    with {:ok, site} <- site(user, args["site"]) do
      params =
        %{
          "site_id" => site.domain,
          "metrics" => args["metrics"] || ["visitors"],
          "date_range" => args["date_range"] || "30d",
          "dimensions" => args["dimensions"] || [],
          "filters" => args["filters"] || [],
          "include" => %{"imports" => Map.get(args, "include_imports", true)},
          "pagination" => %{"limit" => args["limit"] || 100}
        }
        |> then(fn p ->
          if args["order_by"], do: Map.put(p, "order_by", args["order_by"]), else: p
        end)

      case Query.parse_and_build(site, params) do
        {:ok, query} -> {:ok, Plausible.Stats.query(site, query)}
        {:error, %QueryError{message: message}} -> {:error, message}
      end
    end
  end

  def call(user, "current_visitors", args) do
    targets =
      case args["site"] do
        nil -> {:ok, sites(user)}
        domain -> with {:ok, site} <- site(user, domain), do: {:ok, [site]}
      end

    with {:ok, list} <- targets do
      counts = Enum.map(list, &%{site: &1.domain, visitors: Plausible.Stats.current_visitors(&1)})
      {:ok, %{total: counts |> Enum.map(& &1.visitors) |> Enum.sum(), sites: counts}}
    end
  end

  def call(user, "list_goals", args) do
    with {:ok, site} <- site(user, args["site"]) do
      goals = Plausible.Goals.for_site(site)
      main = goals |> Enum.map(& &1.id) |> PlausiblePlus.MainGoals.ids()

      {:ok,
       Enum.map(
         goals,
         &%{
           id: &1.id,
           main: &1.id in main,
           name: Plausible.Goal.display_name(&1),
           type: if(&1.page_path, do: "page", else: "event"),
           page_path: &1.page_path,
           event_name: &1.event_name
         }
       )}
    end
  end

  def call(user, "set_main_goals", args) do
    with {:ok, site} <- site(user, args["site"], [:owner, :admin, :editor, :super_admin]),
         names when is_list(names) <- args["goals"],
         :ok <- PlausiblePlus.MainGoals.set(site, names) do
      {:ok, %{site: site.domain, main_goals: names}}
    else
      {:error, _} = error -> error
      _ -> {:error, "Parameter `goals` (list of goal names) is required"}
    end
  end

  def call(user, "list_funnels", args) do
    with {:ok, site} <- site(user, args["site"]) do
      {:ok, Enum.map(Funnels.list(site), &funnel_json/1)}
    end
  end

  def call(user, "run_funnel", args) do
    with {:ok, site} <- site(user, args["site"]),
         {:ok, funnel} <- funnel_for_run(site, args),
         {:ok, {from, to}} <- utc_range(site, args["date_range"] || "30d") do
      {:ok, Funnels.run(site, funnel, from, to)}
    end
  end

  def call(user, "save_funnel", args) do
    with {:ok, site} <- site(user, args["site"], [:owner, :admin, :editor]) do
      attrs = Map.take(args, ["name", "steps", "scope", "mode"])

      case Funnels.create(site, attrs) do
        {:ok, funnel} ->
          {:ok, funnel_json(funnel)}

        {:error, changeset} ->
          {:error, inspect(Ecto.Changeset.traverse_errors(changeset, fn {m, _} -> m end))}
      end
    end
  end

  def call(user, "revenue", args) do
    with {:ok, site} <- site(user, args["site"]),
         {:ok, {from, to}} <- utc_range(site, args["date_range"] || "30d") do
      breakdown =
        if args["breakdown"] in Revenue.breakdowns(), do: args["breakdown"], else: "goal"

      {:ok, Revenue.report(site, from, to, breakdown)}
    end
  end

  def call(user, "list_annotations", args) do
    with {:ok, site} <- site(user, args["site"]) do
      from = date_or(args["from"], ~D[1970-01-01])
      to = date_or(args["to"], ~D[2999-12-31])
      {:ok, PlausiblePlus.Annotations.list(site, from, to)}
    end
  end

  def call(user, "list_changes", args) do
    with {:ok, site} <- site(user, args["site"]),
         :ok <- team_member(site, user),
         [_ | _] <- PlausiblePlus.Github.repos(site) do
      to = date_or(args["to"], PlausiblePlus.Changes.today(site))
      from = Enum.max([date_or(args["from"], Date.add(to, -29)), Date.add(to, -180)], Date)
      result = PlausiblePlus.Changes.list(site, from, to)

      {:ok,
       %{
         from: from,
         to: to,
         maintenance_commits_left_out: result.quiet,
         changes:
           Enum.map(result.changes, fn change ->
             %{
               from: change.from,
               date: change.date,
               commits: Enum.map(change.commits, & &1.title),
               pages: change.pages,
               other_changes_within_a_week: change.nearby,
               effects: change.effects
             }
           end)
       }}
    else
      [] -> {:error, "No GitHub repository connected (Site settings → Integrations)"}
      error -> error
    end
  end

  def call(user, "add_annotation", args) do
    with {:ok, site} <- site(user, args["site"], [:owner, :admin, :editor, :super_admin]),
         {:ok, id} <- PlausiblePlus.Annotations.create(site, user, args["date"], args["text"]) do
      {:ok, %{id: id, site: site.domain, date: args["date"], text: args["text"]}}
    end
  end

  def call(user, "post_to_slack", args) do
    text = String.trim(args["text"] || "")

    teams =
      user
      |> Plausible.Teams.Users.teams(roles: [:owner, :admin])
      |> Enum.filter(&PlausiblePlus.Alerts.get(&1).webhook_url)

    teams =
      case args["team"] do
        name when is_binary(name) and name != "" ->
          Enum.filter(teams, &(String.downcase(&1.name || "") == String.downcase(name)))

        _ ->
          teams
      end

    cond do
      text == "" ->
        {:error, "Parameter `text` is required"}

      String.length(text) > 3500 ->
        {:error, "The message is too long (max 3500 characters)"}

      teams == [] ->
        {:error,
         "No team with Slack connected (Team settings → Alerts) where you are owner or admin"}

      length(teams) > 1 ->
        {:error,
         "Several teams have Slack connected, pass `team`: #{Enum.map_join(teams, ", ", & &1.name)}"}

      true ->
        [team] = teams

        case PlausiblePlus.Alerts.post(PlausiblePlus.Alerts.get(team).webhook_url, text) do
          :ok -> {:ok, %{posted: true, team: team.name}}
          {:error, reason} -> {:error, "Slack did not accept the message: #{reason}"}
        end
    end
  end

  def call(_user, name, _args), do: {:error, "Unknown tool #{name}"}

  defp date_or(value, default) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> date
      _ -> default
    end
  end

  defp date_or(_, default), do: default

  # ---------- Helpers ----------

  # commit messages are for the team only, not for guests of a single site
  defp team_member(site, user) do
    case Plausible.Teams.Memberships.site_role(site, user) do
      {:ok, {:team_member, _}} -> :ok
      _ -> {:error, "Only members of the team can see commits"}
    end
  end

  # site id => label names (Plausible Plus labels of the site's team)
  defp labels_by_site(sites) do
    sites
    |> Enum.map(& &1.team_id)
    |> Enum.uniq()
    |> Enum.flat_map(&PlausiblePlus.SiteLabels.list(%{id: &1}))
    |> Enum.flat_map(fn label -> Enum.map(label.site_ids, &{&1, label.name}) end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  # every site the user can see, in all teams (Plausible.Sites.list only
  # covers one team), without the consolidated "All sites" views
  defp sites(user) do
    user
    |> Plausible.Sites.for_user_query()
    |> Plausible.Repo.all()
    |> Enum.uniq_by(& &1.id)
    |> Enum.reject(& &1.consolidated)
    |> Enum.sort_by(& &1.domain)
  end

  defp site(user, domain, roles \\ [:owner, :admin, :editor, :viewer, :super_admin])

  defp site(_user, nil, _roles), do: {:error, "Parameter `site` (domain) is required"}

  defp site(user, domain, roles) do
    case Plausible.Sites.get_for_user(user, domain, roles: roles) do
      %Plausible.Site{} = site -> {:ok, site}
      nil -> {:error, "Site #{domain} not found or no access"}
    end
  end

  defp funnel_for_run(site, %{"funnel_id" => id} = args) when is_integer(id) do
    case Funnels.get(site, id) do
      nil ->
        {:error, "Funnel #{id} not found"}

      funnel ->
        {:ok, %{funnel | scope: args["scope"] || funnel.scope, mode: args["mode"] || funnel.mode}}
    end
  end

  defp funnel_for_run(site, %{"steps" => steps} = args) when is_list(steps) do
    changeset =
      Funnel.changeset(%Funnel{}, %{
        "site_id" => site.id,
        "name" => "Ad-hoc funnel",
        "steps" => steps,
        "scope" => args["scope"] || "session",
        "mode" => args["mode"] || "sequential"
      })

    if changeset.valid?,
      do: {:ok, Ecto.Changeset.apply_changes(changeset)},
      else: {:error, inspect(Ecto.Changeset.traverse_errors(changeset, fn {m, _} -> m end))}
  end

  defp funnel_for_run(_site, _args), do: {:error, "Pass funnel_id or steps"}

  defp utc_range(site, date_range) do
    params = %{"site_id" => site.domain, "metrics" => ["visitors"], "date_range" => date_range}

    case Query.parse_and_build(site, params) do
      {:ok, %{utc_time_range: %{first: first, last: last}}} -> {:ok, {first, last}}
      {:error, %QueryError{message: message}} -> {:error, message}
    end
  end

  defp funnel_json(funnel) do
    %{
      id: funnel.id,
      name: funnel.name,
      scope: funnel.scope,
      mode: funnel.mode,
      steps: funnel.steps
    }
  end
end
