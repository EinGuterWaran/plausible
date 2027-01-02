defmodule PlausibleWeb.Plus.SignupSourceController do
  @moduledoc """
  Plausible Plus: tells the servers of your own projects where a new signup came from.

  The projects authenticate with the SHA-256 hash of the Slack webhook that they use for their
  signup messages. Plausible knows the same webhook (`SLACK_SIGNUP_WEBHOOK_URL`), so there is no
  second secret to hand around. Without it the endpoint does not exist.
  """
  use PlausibleWeb, :controller

  alias Plausible.RateLimit

  @max_per_minute 60

  def show(conn, params) do
    with {:secret, secret} when is_binary(secret) and secret != "" <-
           {:secret, Application.get_env(:plausible, :plus_signup_webhook_url)},
         {:auth, true} <- {:auth, authorized?(conn, secret)},
         {:rate, {:allow, _}} <-
           {:rate, RateLimit.check_rate("plus:signup-source", 60_000, @max_per_minute)},
         {:params, %{"site" => domain, "ip" => ip, "user_agent" => user_agent}}
         when is_binary(domain) and is_binary(ip) and is_binary(user_agent) <- {:params, params},
         {:ip, {:ok, _}} <- {:ip, :inet.parse_strict_address(String.to_charlist(ip))},
         {:site, %Plausible.Site{} = site} <- {:site, Plausible.Sites.get_by_domain(domain)} do
      case PlausiblePlus.SignupSource.find(site, ip, user_agent) do
        nil -> json(conn, %{found: false})
        result -> json(conn, Map.put(result, :found, true))
      end
    else
      {:secret, _} -> error(conn, 404, "Not found")
      {:auth, _} -> error(conn, 401, "Invalid or missing key")
      {:rate, _} -> error(conn, 429, "Too many requests")
      {:site, _} -> error(conn, 404, "Unknown site")
      _ -> error(conn, 400, "Expected site, ip and user_agent")
    end
  end

  defp authorized?(conn, secret) do
    expected = :crypto.hash(:sha256, String.trim(secret)) |> Base.encode16(case: :lower)

    case get_req_header(conn, "authorization") do
      ["Bearer " <> key] -> Plug.Crypto.secure_compare(String.trim(key), expected)
      _ -> false
    end
  end

  defp error(conn, status, message), do: conn |> put_status(status) |> json(%{error: message})
end
