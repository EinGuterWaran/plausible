# Plausible Plus

This is Plausible Community Edition with a few extra features. Branch `plus` = latest Plausible CE release + the Plus features. Everything else is unchanged Plausible.

## Features

| Feature | Where |
| --- | --- |
| **Funnels** | Site settings → Funnels, and the "Funnels" tab on the dashboard |
| **Revenue** | Tracked with the normal `revenue` option, shown in the "Revenue" tab on the dashboard |
| **All sites** | Consolidated view: an "All sites" card on the sites page that opens a full dashboard with all sites of the team combined. Uses the consolidated view support that is already in Plausible core |
| **Time range on the sites page** | Dropdown next to the search: realtime (current visitors), last 60 minutes, last 24 hours, 7 days, 30 days, 12 months or all time for the cards (longer ranges include imported data), the "All sites" card and sorting. Remembered per user |
| **Current visitors** | Green dot "N current visitors" next to the dropdowns, over all sites of the team (or the selected label). Refreshes every 30 seconds, a click switches to realtime |
| **Labels** | Group sites with labels (e.g. one per business) and filter the sites page with chips. The "All sites" card then shows the totals of that label. Remembered per user |
| **Chart values on hover** | The small charts on the sites page show date/hour and visitors on hover |
| **Sort sites** | Sort dropdown next to the search on the sites page: most/fewest visitors (in the selected time range), name A-Z/Z-A. Pinned sites stay on top, the choice is remembered per user |
| **Slack alerts** | Team settings → Alerts: connect a Slack incoming webhook and get a message when a site stops tracking (and when it is back), traffic spikes (with the top source) or drops. Checked hourly by an Oban job. "Usual" is the median of the same time window on the 7 days before, and a site needs 7 full days of its own tracking data before it gets alerts. Tracking stopped fires when a site is quiet for 1.5x its longest quiet stretch of the past week (at least 4 hours); a traffic drop is reported once, not again until traffic has recovered |
| **Annotations** | Notes on a date in the dashboard graph (e.g. launches, newsletters). Editors add them with the note icon above the graph, everyone who can see the dashboard sees them. The "All sites" dashboard also shows the notes of its sites. Claude can read and add them (MCP tools list_annotations, add_annotation). Stored in `plausible_plus.annotations`, separate from Plausible's own annotations that are coming in a later CE release |
| **Slack from Claude** | MCP tool post_to_slack sends a message as the Plausible bot into the Slack channel of Team settings → Alerts (used by the Monday digest) |
| **Labels in Claude** | list_sites and overview_all_sites return each site's labels, so the weekly digest can group by business |
| **Install as an app** | Plausible is a progressive web app: "Add to Home Screen" on iPhone (Safari share menu) or "Install app" in Chrome/Android opens it full screen with its own icon, starting on the sites page. Manifest at `/manifest.webmanifest`, service worker at `/sw.js` (only an offline page, nothing is cached) |
| **Mobile sites page** | On phones and tablets the search gets its own row, the time range and sort dropdowns share the next, the label chips scroll sideways |
| **Create a team** | "Create new team" with a plus right below the teams in the account menu (like Plausible Cloud), from anywhere, creates a new empty team (like newer Plausible versions) |
| **Site access** | Team settings → Site access: one matrix of sites and people. Give guests Viewer/Editor per site, limit team members to specific sites, invite people for selected sites |
| **Profile picture** | Account settings → Preferences: upload your own picture instead of Gravatar |
| **Site icons** | When DuckDuckGo has no favicon for one of your sites, Plausible reads it from the site itself (`<link rel="icon">` incl. SVG/PNG/JPG, Apple touch icon, then `/favicon.ico`). Only for sites in this instance. Sites without any icon get the placeholder for a day instead of 30 days |
| **Sites API** | `/api/v1/sites` (same paths as Plausible's Sites API) |
| **Hour and minute drill-down** | Click a bar in the day graph to open that hour (graph in minutes, `period=hour&date=YYYY-MM-DD&hour=H` in the URL). The whole dashboard, all filters and the visitor log follow the hour. "Back to the whole day" returns. No comparison in this view |
| **Visitor log and journey** | Card at the end of the dashboard: one row per visitor of the selected period, last seen first, with name and avatar, place, device, source and the path through the site including goals. Tabs: engaged (2+ pages or 30+ seconds), reached a goal (custom event goals), everyone. Respects all dashboard filters. A click opens the journey: every visit with pages, time on page, scroll depth, goals and event properties; arrow keys move through the list. Only for signed in team members: hidden on public dashboards, shared links, embeds and "All sites". Names (`visitor-names.ts`) and faces (`visitor-faces.ts`, one set per world region) fit the country and are made up, stable per daily rotating Plausible user id, no new cookies or identifiers. Faces: Open Peeps by Pablo Stanley (CC0), `priv/static/images/plus/visitors/`. Endpoints `/api/stats/:domain/plus-visitors` and `/api/stats/:domain/plus-visitors/:id?date=` |
| **Globe** | Globe icon next to the current visitors (or press G), also in "All sites": who is online now, live events, day and night, and a replay of the last 24 hours. Click a visitor to open the journey. Drawn in the browser with the map Plausible already ships, no map provider. City coordinates: `priv/plausible_plus/` (GeoNames, CC BY 4.0). Same access as the visitor log |
| **What you shipped (GitHub)** | Connect repositories in Site settings → Integrations. Commits appear as dots on the time axis of the graph and as a list with their effect, see below |
| **Hide obvious bots** | On for every site by default, new ones included. Robot icon in the graph toolbar and on the sites page: how many visitors of the period look like bots, and a switch that hides them from all numbers of the site (dashboard, API, MCP, sites page, alerts, funnels, globe), also for the past. A visit counts as an obvious bot when it has no source, consists of exactly one pageview and never sent anything afterwards, not even engagement (`PlausiblePlus.Bots`). Filtered when reading, nothing is deleted. Saved per site. The switch on the sites page changes all sites of the team, or those of the selected label (owners and admins). Imported data cannot be filtered. Current visitors and realtime are not filtered, a visit is judged after 30 minutes |
| **Source of a signup** | `POST /api/plus/signup-source` tells your own servers where someone who just signed up came from, see below |
| **Claude (MCP)** | `/api/plus/mcp` lets Claude read and analyse your stats |

### What you shipped

**Setup:** an owner or admin adds one read-only GitHub token per team (fine-grained, permission "Contents: read"), stored encrypted. Each site gets up to 5 repositories, the matching ones are suggested, also for all other sites of the team at once. An Oban job reads new commits every 15 minutes (last 120 days on first connect). Stored are message, author, date and the names of changed files, never code. The only file it reads is `plausible-pages.json` (see below).

**What counts as a change:** all commits of a day are one change. Commits on a branch count from the day of the merge. Merges, bots, dependency updates, tests, CI, docs and formatting are left out (but listed in the details). File names are translated to pages for Next.js, SvelteKit, Astro, Nuxt and Markdown content (`PlausiblePlus.Github.Classifier`).

**Other projects** can say which file belongs to which pages, with a `plausible-pages.json` in the root of the repository. It is read with the next commit, also counts for past commits and wins over the built-in rules:

```json
{
  "scripts/baby-pages.ts": ["/baby/**", "/en/baby/**"],
  "scripts/layout.ts": "site",
  "server/**": []
}
```

Up to 6 pages per entry (wildcards `*` and `**` like goals), `"site"` for the whole site, `[]` for files that visitors never notice. The longest matching entry counts.

**Effect:** up to 14 days before are compared with 7 or 14 full days after (`PlausiblePlus.Changes`): visitors, bounce rate, conversion rate and visitors of the changed pages. It is only called an effect when it is at least 15% and clearly outside the usual ups and downs (Welch's t of at least 3). A page has to move more than the rest of the site. If the number was already moving that way before the change, it is shown as a trend and not credited. If several changes within a week could explain the same movement of the whole site, only the strongest gets the credit. Neighbouring days (up to 3) whose t differs by less than 1 cannot be told apart and become one release, compared from before the first to after the last day.

Bounce and conversion rate are compared on the same landing pages (the 40 with the most visits, with at least 10 visits on both sides), because they also move when visitors just land on other pages. If only the mix of landing pages changed, the change gets no blame or credit. Imported stats and sites with too few visits per page fall back to the rate of the whole site.

**Conversion rate:** the star next to a goal (Site settings → Goals, or the MCP tool set_main_goals) says which goals count (`PlausiblePlus.MainGoals`). Without a star all custom events count, except 404. There is no conversion rate for a change with fewer than 20 conversions, or when more than 20% of them come from goals that are only tracked since then.

This is a before/after comparison, not proof.

Only members of the team see commits, guests of a single site do not.

### Funnels

2 to 8 steps. A step is a goal, a page path (wildcards `*` and `**` like goals) or a custom event name.

- **Per visit** (default): all steps within one visit. **Per visitor**: steps may span several visits in the selected period.
- **Other activity allowed** (default): other pages between the steps are fine. **Steps directly in a row**: the next step must be the very next event.

Funnels use all traffic of the selected period. Dashboard filters are not applied to funnels.

### Revenue

Send revenue with a custom event, exactly as in the Plausible docs:

```js
plausible("Purchase", { revenue: { amount: 99.5, currency: "EUR" } })
```

The Community Edition normally drops this. Plus stores it in the event. There is no currency conversion: totals are shown per currency. Revenue sent as custom properties `revenue` and `currency` is counted too.

### Sites API

Authenticate with any Plausible API key (`Authorization: Bearer <key>`). Reads need access to the site. Creating, renaming and deleting sites needs the role owner or admin. Goals, shared links and custom properties need at least editor.

| Method | Path |
| --- | --- |
| GET | `/api/v1/sites` |
| GET | `/api/v1/sites/teams` |
| POST | `/api/v1/sites` `{"domain", "timezone", "team_id"?}` |
| GET / PUT / DELETE | `/api/v1/sites/:site_id` (PUT `{"domain"}` renames) |
| GET / PUT | `/api/v1/sites/goals` `{"site_id", "goal_type": "event" \| "page", "event_name" \| "page_path"}` |
| DELETE | `/api/v1/sites/goals/:goal_id?site_id=` |
| PUT | `/api/v1/sites/shared-links` `{"site_id", "name"}` |
| GET / PUT | `/api/v1/sites/custom-props` `{"site_id", "property"}` |
| DELETE | `/api/v1/sites/custom-props/:property?site_id=` |

### Source of a signup

For signup notifications (e.g. in Slack) that should say where the person came from. The server of the project asks right after the signup, with the address and browser of the signup request:

```
POST /api/plus/signup-source
Authorization: Bearer <sha256 (hex) of SLACK_SIGNUP_WEBHOOK_URL>
{"site": "example.com", "ip": "203.0.113.7", "user_agent": "Mozilla/5.0 ..."}

{"found": true, "match": "exact", "source": "Google", "campaign": null, "entry_page": "/blog"}
```

- **Setup:** set `SLACK_SIGNUP_WEBHOOK_URL` for Plausible to the same value as in the projects. Without it the endpoint is off (404). Only the hash is sent, never the URL itself.
- **exact:** Plausible's own daily visitor id, the first visit with a source today or yesterday counts. `source: null` means direct.
- **likely:** only for IPv6 addresses, when this Plausible itself is reachable over IPv4 only and the ids therefore differ: the one visitor of the last 30 minutes with the same browser, system, device and country. With two or more candidates there is no answer.
- **Not found:** ad blocker, or the visit was more than a day or two ago.
- Address and browser are only used for the lookup and not stored. The projects should mention the link between signup and visit in their privacy policy.

### Claude (MCP)

Create an API key in Plausible (Account settings → API keys). Then:

- **Claude (web, desktop, app):** Settings → Connectors → Add custom connector, URL `https://<your plausible>/api/plus/mcp/<api key>`. The URL contains the key, treat it like a password.
- **Claude Code:** `claude mcp add --transport http plausible https://<your plausible>/api/plus/mcp --header "Authorization: Bearer <api key>"`

Tools: list_sites, overview_all_sites, query_stats (Stats API v2), current_visitors, list_goals, list_changes (what was shipped and what happened afterwards), list_funnels, run_funnel, save_funnel, revenue. Claude only sees the sites of the user who owns the key. Everything is read-only except save_funnel, set_main_goals, add_annotation and post_to_slack.

## How it stays updatable

- All Plus code lives in its own folders: `lib/plausible_plus/`, `lib/plausible_web/plus/`, `assets/js/dashboard/plus/`, plus own migrations (`*_plausible_plus_*.exs`, own Postgres schema `plausible_plus`).
- Hooks into Plausible are small and marked with `Plausible Plus`. Most of them are the CE `else` branch of existing `on_ee` blocks. List: `git diff <base release>..plus -- lib/plausible lib/plausible_web/router.ex lib/plausible_web/views lib/plausible_web/controllers lib/plausible_web/live/sites.ex assets/js/dashboard/stats`.
- Plausible master already has its own site sorting (not yet in a CE release). When a release ships it, the merge will conflict in `live/sites.ex`: keep upstream's version and drop `PlausiblePlus.SiteSort`.
- No code from Plausible's Enterprise folders (`extra/`) is used.

## Automation

- **`plus-image.yml`**: every push to `plus` builds `ghcr.io/<owner>/plausible:plus` (also `:latest` and `:plus-<sha>`).
- **`plus-sync.yml`**: every Monday it checks for a new stable Plausible release, merges it into `plus` and rebuilds the image. On merge conflicts the run fails and nothing changes; resolve the conflict locally and push.

## Running it

Use the official Community Edition setup and replace the image with `ghcr.io/<owner>/plausible:plus`. Migrations run on start as usual. To go back, switch to the official image again (the extra table in schema `plausible_plus` does not bother Plausible).

## License

Plausible Community Edition is licensed under AGPLv3, and so are these changes.
