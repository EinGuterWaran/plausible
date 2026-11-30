defmodule PlausibleWeb.Plus.McpController do
  @moduledoc """
  Plausible Plus: MCP server (Model Context Protocol, Streamable HTTP, stateless, JSON responses).

  Lets Claude read and analyse Plausible. Authentication with a normal Plausible API key:
    * Claude.ai custom connector: https://<plausible>/api/plus/mcp/<api key>
    * Claude Code: https://<plausible>/api/plus/mcp with "Authorization: Bearer <api key>"
  """
  use PlausibleWeb, :controller

  require Logger

  @protocol_versions ["2025-06-18", "2025-03-26", "2024-11-05"]

  def handle(conn, params) do
    with {:ok, token} <- token(conn, params),
         {:ok, %{api_key: api_key}} <- Plausible.Auth.find_api_key(token) do
      user = Plausible.Repo.preload(api_key, :user).user
      dispatch(conn, user, conn.body_params)
    else
      _ -> conn |> put_status(401) |> json(%{error: "Invalid or missing Plausible API key"})
    end
  end

  # No server-initiated stream: GET is not supported in stateless mode
  def stream(conn, _params) do
    conn |> put_resp_header("allow", "POST") |> send_resp(405, "")
  end

  defp token(_conn, %{"token" => token}) when is_binary(token) and token != "", do: {:ok, token}

  defp token(conn, _params) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> {:ok, String.trim(token)}
      _ -> :error
    end
  end

  defp dispatch(conn, user, %{"_json" => batch}) when is_list(batch) do
    responses = batch |> Enum.map(&respond(user, &1)) |> Enum.reject(&is_nil/1)
    if responses == [], do: send_resp(conn, 202, ""), else: json(conn, responses)
  end

  defp dispatch(conn, user, %{"jsonrpc" => _} = message) do
    case respond(user, message) do
      nil -> send_resp(conn, 202, "")
      response -> json(conn, response)
    end
  end

  defp dispatch(conn, _user, _),
    do: conn |> put_status(400) |> json(%{error: "Expected a JSON-RPC message"})

  # Notifications have no id and get no response
  defp respond(_user, %{"method" => "notifications/" <> _}), do: nil
  defp respond(_user, %{"method" => _} = msg) when not is_map_key(msg, "id"), do: nil

  defp respond(_user, %{"id" => id, "method" => "initialize", "params" => params}) do
    requested = params["protocolVersion"]
    version = if requested in @protocol_versions, do: requested, else: hd(@protocol_versions)

    result(id, %{
      protocolVersion: version,
      capabilities: %{tools: %{listChanged: false}},
      serverInfo: %{name: "plausible", title: "Plausible Analytics", version: "plus-1"},
      instructions: PlausiblePlus.Mcp.instructions()
    })
  end

  defp respond(_user, %{"id" => id, "method" => "ping"}), do: result(id, %{})

  defp respond(_user, %{"id" => id, "method" => "tools/list"}),
    do: result(id, %{tools: PlausiblePlus.Mcp.tools()})

  defp respond(user, %{
         "id" => id,
         "method" => "tools/call",
         "params" => %{"name" => name} = params
       }) do
    args = params["arguments"] || %{}

    content =
      try do
        case PlausiblePlus.Mcp.call(user, name, args) do
          {:ok, data} ->
            %{content: [%{type: "text", text: Jason.encode!(data, pretty: true)}], isError: false}

          {:error, message} ->
            %{content: [%{type: "text", text: to_string(message)}], isError: true}
        end
      rescue
        e ->
          Logger.error("[Plausible Plus MCP] #{name} failed: #{Exception.message(e)}")

          %{
            content: [%{type: "text", text: "Tool failed: #{Exception.message(e)}"}],
            isError: true
          }
      end

    result(id, content)
  end

  defp respond(_user, %{"id" => id, "method" => method}),
    do: %{jsonrpc: "2.0", id: id, error: %{code: -32601, message: "Method not found: #{method}"}}

  defp respond(_user, %{"id" => id}),
    do: %{jsonrpc: "2.0", id: id, error: %{code: -32600, message: "Invalid request"}}

  defp result(id, result), do: %{jsonrpc: "2.0", id: id, result: result}
end
