defmodule PlausiblePlus.SiteSort do
  @moduledoc """
  Plausible Plus: sorting for the sites list (most/fewest visitors in the
  selected time range, name A-Z / Z-A). Pending invitations stay first and pinned
  sites stay on top, like in Plausible Cloud. The choice is remembered per
  user in `plausible_plus.user_settings`.
  """

  alias Plausible.Repo

  @options [
    {"visitors_desc", "Most visitors"},
    {"visitors_asc", "Fewest visitors"},
    {"name_asc", "Name A-Z"},
    {"name_desc", "Name Z-A"}
  ]
  @default "visitors_desc"
  @page_size 24

  def options, do: @options
  def default, do: @default
  def valid?(sort), do: Enum.any?(@options, fn {key, _} -> key == sort end)

  def label(sort),
    do: Enum.find_value(@options, "Most visitors", fn {k, l} -> if k == sort, do: l end)

  def get(%{id: user_id}) do
    case Repo.query("SELECT sites_sort FROM plausible_plus.user_settings WHERE user_id = $1", [
           user_id
         ]) do
      {:ok, %{rows: [[sort]]}} when is_binary(sort) -> if valid?(sort), do: sort, else: @default
      _ -> @default
    end
  rescue
    _ -> @default
  end

  def get(_), do: @default

  def put(%{id: user_id}, sort) do
    if valid?(sort) do
      Repo.query(
        """
        INSERT INTO plausible_plus.user_settings (user_id, sites_sort, updated_at)
        VALUES ($1, $2, now())
        ON CONFLICT (user_id) DO UPDATE SET sites_sort = EXCLUDED.sites_sort, updated_at = now()
        """,
        [user_id, sort]
      )
    end

    :ok
  rescue
    _ -> :ok
  end

  @doc """
  Same result shape as `Plausible.Sites.list_with_invitations/3` (a
  `Scrivener.Page`), sorted by `sort`.
  """
  def list_with_invitations(sort, user, params, opts) do
    label_ids = Keyword.get(opts, :site_ids)
    opts = Keyword.drop(opts, [:site_ids])

    if sort == "name_asc" and is_nil(label_ids) do
      # Plausible's own order: invitations, pinned, then domain A-Z
      Plausible.Sites.list_with_invitations(user, params, opts)
    else
      all =
        Plausible.Sites.list_with_invitations(
          user,
          Map.merge(params, %{"page" => "1", "page_size" => "10000"}),
          opts
        )

      period = Keyword.get(opts, :period, PlausiblePlus.SitePeriod.default())

      # a label is selected: only its sites (open invitations stay visible)
      all =
        if label_ids do
          %{
            all
            | entries:
                Enum.filter(all.entries, &(&1.entry_type == "invitation" or &1.id in label_ids))
          }
        else
          all
        end

      visitors =
        if String.starts_with?(sort, "visitors"),
          do: visitors(all.entries, period),
          else: %{}

      entries = sort_entries(all.entries, sort, visitors)
      paginate(entries, params)
    end
  end

  defp sort_entries(entries, sort, visitors) do
    {invitations, rest} = Enum.split_with(entries, &(&1.entry_type == "invitation"))
    {pinned, others} = Enum.split_with(rest, &(&1.entry_type == "pinned_site"))

    invitations ++ pinned ++ Enum.sort_by(others, &key(&1, sort, visitors), sorter(sort))
  end

  defp key(site, "name_desc", _), do: site.domain
  defp key(site, "name_asc", _), do: site.domain
  defp key(site, _visitors_sort, visitors), do: {Map.get(visitors, site.domain, 0), site.domain}

  defp sorter("name_desc"), do: :desc
  defp sorter("name_asc"), do: :asc
  defp sorter("visitors_asc"), do: &visitors_asc/2
  defp sorter(_), do: &visitors_desc/2

  # most visitors first, ties by name A-Z
  defp visitors_desc({v1, d1}, {v2, d2}), do: v1 > v2 or (v1 == v2 and d1 <= d2)
  defp visitors_asc({v1, d1}, {v2, d2}), do: v1 < v2 or (v1 == v2 and d1 <= d2)

  defp visitors(sites, period) do
    PlausiblePlus.SitePeriod.visitors(sites, period)
  rescue
    _ -> %{}
  end

  defp paginate(entries, params) do
    total = length(entries)
    total_pages = max(ceil(total / @page_size), 1)

    page =
      case Integer.parse(to_string(params["page"] || "1")) do
        {n, _} when n >= 1 -> min(n, total_pages)
        _ -> 1
      end

    %Scrivener.Page{
      entries: Enum.slice(entries, (page - 1) * @page_size, @page_size),
      page_number: page,
      page_size: @page_size,
      total_entries: total,
      total_pages: total_pages
    }
  end
end
