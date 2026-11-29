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
      "run_funnel for conversion funnels and revenue for tracked revenue. " <>
      "Visitors are unique per site, visits are sessions, bounce_rate is in percent, visit_duration in seconds."
  end

  def tools do
    [
      tool(
        "list_sites",
        "All websites you can access in Plausible, with domain and timezone.",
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
        "list_goals",
        "Goals of a site (page goals and custom event goals).",
        %{"site" => %{"type" => "string"}},
        ["site"]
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
    {:ok, Enum.map(sites(user), &%{domain: &1.domain, timezone: &1.timezone})}
  end

  def call(user, "overview_all_sites", args) do
    period = Map.get(args, "date_range", "30d")
    sites = sites(user)

    per_site =
      Enum.map(sites, fn site ->
        stats = PlausibleWeb.Plus.Live.AllSites.compute([site], period)
        %{site: site.domain, current: stats.current, change_percent: stats.change}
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
      {:ok,
       site
       |> Plausible.Goals.for_site()
       |> Enum.map(
         &%{
           id: &1.id,
           name: Plausible.Goal.display_name(&1),
           type: if(&1.page_path, do: "page", else: "event"),
           page_path: &1.page_path,
           event_name: &1.event_name
         }
       )}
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

  def call(_user, name, _args), do: {:error, "Unknown tool #{name}"}

  # ---------- Helpers ----------

  defp sites(user) do
    Plausible.Sites.list(user, %{"page_size" => 1000}).entries
    |> Enum.reject(& &1.consolidated)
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
