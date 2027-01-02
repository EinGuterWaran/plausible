defmodule PlausibleWeb.Plus.SignupSourceControllerTest do
  use PlausibleWeb.ConnCase

  @webhook "https://hooks.slack.test/services/abc"
  @chrome "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
  @firefox "Mozilla/5.0 (X11; Linux x86_64; rv:130.0) Gecko/20100101 Firefox/130.0"
  @ipv6 "2001:db8::1"

  setup do
    Application.put_env(:plausible, :plus_signup_webhook_url, @webhook)
    Application.put_env(:plausible, :plus_signup_source_retry_ms, 0)

    on_exit(fn ->
      Application.delete_env(:plausible, :plus_signup_webhook_url)
      Application.delete_env(:plausible, :plus_signup_source_retry_ms)
    end)

    {:ok, site: new_site()}
  end

  defp ask(site, ip, user_agent, key \\ nil) do
    key = key || Base.encode16(:crypto.hash(:sha256, @webhook), case: :lower)

    build_conn()
    |> put_req_header("authorization", "Bearer " <> key)
    |> put_req_header("content-type", "application/json")
    |> post(
      "/api/plus/signup-source",
      Jason.encode!(%{site: site.domain, ip: ip, user_agent: user_agent})
    )
  end

  # through the real event endpoint, so that the visitor id is the one Plausible computes
  defp visit(site, ip, user_agent, path, referrer \\ nil) do
    build_conn()
    |> put_req_header("user-agent", user_agent)
    |> put_req_header("x-forwarded-for", ip)
    |> put_req_header("content-type", "text/plain")
    |> post(
      "/api/event",
      Jason.encode!(%{
        name: "pageview",
        domain: site.domain,
        url: "https://www.#{site.domain}#{path}",
        referrer: referrer
      })
    )
    |> response(202)

    Plausible.Event.WriteBuffer.flush()
    Plausible.Session.WriteBuffer.flush()
  end

  test "finds the source and entry page of the same visitor", %{site: site} do
    visit(site, "8.8.8.8", @chrome, "/blog/post?utm_campaign=launch", "https://www.google.com/")
    visit(site, "8.8.8.8", @chrome, "/signup")
    visit(site, "9.9.9.9", @chrome, "/other", "https://www.reddit.com/")

    assert json_response(ask(site, "8.8.8.8", @chrome), 200) == %{
             "found" => true,
             "match" => "exact",
             "source" => "Google",
             "campaign" => "launch",
             "entry_page" => "/blog/post"
           }
  end

  test "a direct visitor has no source", %{site: site} do
    visit(site, "8.8.8.8", @chrome, "/")

    assert %{"found" => true, "match" => "exact", "source" => nil, "entry_page" => "/"} =
             json_response(ask(site, "8.8.8.8", @chrome), 200)
  end

  test "does not guess for an unknown IPv4 address", %{site: site} do
    visit(site, "8.8.8.8", @chrome, "/", "https://www.google.com/")

    assert json_response(ask(site, "7.7.7.7", @chrome), 200) == %{"found" => false}
  end

  test "IPv6: the only recent visitor with the same device is likely", %{site: site} do
    visit(site, "8.8.8.8", @chrome, "/", "https://www.google.com/")
    visit(site, "9.9.9.9", @firefox, "/", "https://www.reddit.com/")

    assert %{"found" => true, "match" => "likely", "source" => "Google"} =
             json_response(ask(site, @ipv6, @chrome), 200)
  end

  test "IPv6: no answer with several candidates", %{site: site} do
    visit(site, "8.8.8.8", @chrome, "/", "https://www.google.com/")
    visit(site, "9.9.9.9", @chrome, "/", "https://www.reddit.com/")

    assert json_response(ask(site, @ipv6, @chrome), 200) == %{"found" => false}
  end

  test "IPv6: an obvious bot is not a candidate", %{site: site} do
    visit(site, "8.8.8.8", @chrome, "/", "https://www.google.com/")
    visit(site, "9.9.9.9", @chrome, "/")

    assert %{"match" => "likely", "source" => "Google"} =
             json_response(ask(site, @ipv6, @chrome), 200)
  end

  test "other sites are not searched", %{site: site} do
    visit(new_site(), "8.8.8.8", @chrome, "/", "https://www.google.com/")
    assert json_response(ask(site, "8.8.8.8", @chrome), 200) == %{"found" => false}
  end

  test "needs the key", %{site: site} do
    assert json_response(ask(site, "8.8.8.8", @chrome, "wrong"), 401)
    assert json_response(post(build_conn(), "/api/plus/signup-source", %{}), 401)
  end

  test "is off without the webhook", %{site: site} do
    Application.delete_env(:plausible, :plus_signup_webhook_url)
    assert json_response(ask(site, "8.8.8.8", @chrome), 404)
  end

  test "rejects unknown sites and broken addresses", %{site: site} do
    assert json_response(ask(%{domain: "nope.example"}, "8.8.8.8", @chrome), 404)
    assert json_response(ask(site, "not an ip", @chrome), 400)
  end
end
