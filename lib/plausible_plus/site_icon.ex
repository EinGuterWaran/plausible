defmodule PlausiblePlus.SiteIcon do
  @moduledoc """
  Plausible Plus: fallback for site icons.

  Plausible gets favicons from DuckDuckGo, which mostly looks at `/favicon.ico`
  and has nothing for sites that only declare an SVG, PNG or JPG icon in their
  HTML. When DuckDuckGo has no icon, `PlausibleWeb.Favicon` calls `fetch/1`,
  which reads the icon from the site itself:

  1. `<link rel="icon">` / `<link rel="apple-touch-icon">` on the start page
     (SVG first, then the larger bitmaps, then the Apple touch icon)
  2. `/favicon.ico`

  Only domains that are sites in this Plausible instance are fetched. The
  favicon endpoint is public, so without this check anyone could make the
  server request arbitrary hosts.

  The bytes are checked to really be an image (PNG, ICO, JPEG, GIF, WebP or
  SVG), so an HTML error page served with status 200 is not passed on.
  """

  import Ecto.Query

  @timeout 5_000
  @max_bytes 1_000_000
  @user_agent "Mozilla/5.0 (compatible; PlausiblePlus/1.0; site icon)"

  @type icon :: %{body: binary(), content_type: String.t()}

  @doc """
  Returns `{:ok, icon}`, `:error` when the site has no usable icon, or
  `:not_a_site` when the domain is not a site in this instance.
  """
  @spec fetch(String.t()) :: {:ok, icon()} | :error | :not_a_site
  def fetch(domain) when is_binary(domain) do
    if valid_hostname?(domain) and site?(domain) do
      find_icon(domain)
    else
      :not_a_site
    end
  end

  defp site?(domain) do
    Plausible.Repo.exists?(from(s in Plausible.Site, where: s.domain == ^domain))
  rescue
    _ -> false
  end

  # Hostnames only: no ports, paths, user info or IP addresses.
  defp valid_hostname?(domain) do
    String.match?(
      domain,
      ~r/^(?!\d+\.\d+\.\d+\.\d+$)[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/i
    )
  end

  defp find_icon(domain) do
    base = "https://#{domain}/"

    links =
      case get(base) do
        {:ok, %{status: 200, body: html}} when is_binary(html) -> icon_links(html, base)
        _ -> []
      end

    (links ++ [base <> "favicon.ico"])
    |> Enum.uniq()
    |> Enum.take(6)
    |> Enum.find_value(:error, &load/1)
  end

  @doc false
  # Icon URLs from the page's <link> tags, best first.
  def icon_links(html, base) do
    case Floki.parse_document(html) do
      {:ok, doc} ->
        doc
        |> Floki.find("link[rel][href]")
        |> Enum.map(&link_info/1)
        |> Enum.filter(& &1.kind)
        |> Enum.sort_by(&rank/1)
        |> Enum.map(&absolute(&1.href, base))
        |> Enum.reject(&is_nil/1)

      _ ->
        []
    end
  end

  defp link_info(el) do
    rels =
      el
      |> attr("rel")
      |> String.downcase()
      |> String.split()

    kind =
      cond do
        "icon" in rels -> :icon
        "apple-touch-icon" in rels or "apple-touch-icon-precomposed" in rels -> :apple
        true -> nil
      end

    %{
      kind: kind,
      href: String.trim(attr(el, "href")),
      type: String.downcase(attr(el, "type")),
      size: largest_size(attr(el, "sizes")),
      dark: String.contains?(attr(el, "media"), "dark")
    }
  end

  defp attr(el, name), do: el |> Floki.attribute(name) |> List.first() |> Kernel.||("")

  defp largest_size(sizes) do
    ~r/(\d+)x\d+/i
    |> Regex.scan(sizes)
    |> Enum.map(fn [_, n] -> String.to_integer(n) end)
    |> Enum.max(fn -> 0 end)
  end

  # Lower is better. SVG scales cleanly, then bigger bitmaps, Apple touch icons
  # last (they often have a solid background). Icons only meant for dark mode
  # come after the others.
  defp rank(%{kind: kind, href: href, type: type, size: size, dark: dark}) do
    svg? =
      type == "image/svg+xml" or
        href |> URI.parse() |> Map.get(:path, "") |> to_string() |> String.ends_with?(".svg")

    group =
      cond do
        kind == :icon and svg? -> 0
        kind == :icon -> 1
        true -> 2
      end

    {if(dark, do: 1, else: 0), group, -size}
  end

  defp absolute("data:" <> _ = href, _base), do: href

  defp absolute(href, base) do
    url = base |> URI.merge(href) |> URI.to_string()
    if String.starts_with?(url, ["https://", "http://"]), do: url, else: nil
  rescue
    _ -> nil
  end

  defp load("data:" <> rest) do
    with [meta, data] <- String.split(rest, ",", parts: 2),
         true <- String.ends_with?(meta, ";base64"),
         {:ok, body} <- Base.decode64(data, ignore: :whitespace),
         {:ok, icon} <- image(body) do
      {:ok, icon}
    else
      _ -> nil
    end
  end

  defp load(url) do
    with {:ok, %{status: 200, body: body}} when is_binary(body) <- get(url),
         {:ok, icon} <- image(body) do
      {:ok, icon}
    else
      _ -> nil
    end
  end

  defp image(body) when byte_size(body) == 0 or byte_size(body) > @max_bytes, do: :error

  defp image(body) do
    case content_type(body) do
      nil -> :error
      type -> {:ok, %{body: body, content_type: type}}
    end
  end

  @doc false
  # Detects the image type from the bytes, not from the server's header.
  def content_type(<<137, 80, 78, 71, _::binary>>), do: "image/png"
  def content_type(<<0, 0, 1, 0, _::binary>>), do: "image/x-icon"
  def content_type(<<0xFF, 0xD8, 0xFF, _::binary>>), do: "image/jpeg"
  def content_type(<<"GIF8", _::binary>>), do: "image/gif"
  def content_type(<<"RIFF", _::binary-size(4), "WEBP", _::binary>>), do: "image/webp"

  def content_type(body) do
    head = body |> binary_part(0, min(byte_size(body), 1024)) |> String.trim_leading()

    if String.starts_with?(head, ["<svg", "<?xml", "<!--"]) and String.contains?(head, "<svg") do
      "image/svg+xml"
    end
  end

  defp get(url) do
    Req.get(url,
      headers: [{"user-agent", @user_agent}, {"accept", "text/html,image/*;q=0.9,*/*;q=0.5"}],
      receive_timeout: @timeout,
      connect_options: [timeout: @timeout],
      max_redirects: 3,
      retry: false,
      decode_body: false
    )
  rescue
    _ -> :error
  end
end
