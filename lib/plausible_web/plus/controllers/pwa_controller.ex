defmodule PlausibleWeb.Plus.PwaController do
  @moduledoc """
  Plausible Plus: makes Plausible installable as an app on phones and
  desktops (a progressive web app). Serves the web app manifest and a small
  service worker that only shows an offline page when there is no
  connection; nothing is cached, so the stats are always live.
  """
  use PlausibleWeb, :controller

  def manifest(conn, _params) do
    manifest = %{
      id: "/sites",
      name: "Plausible",
      short_name: "Plausible",
      description: "Simple, privacy-friendly website analytics",
      start_url: "/sites",
      scope: "/",
      display: "standalone",
      orientation: "any",
      background_color: "#09090b",
      theme_color: "#09090b",
      icons: [
        %{src: "/images/plus/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any"},
        %{src: "/images/plus/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any"},
        %{
          src: "/images/plus/icon-maskable-512.png",
          sizes: "512x512",
          type: "image/png",
          purpose: "maskable"
        }
      ],
      shortcuts: [
        %{
          name: "All sites",
          url: "/sites",
          icons: [%{src: "/images/plus/icon-192.png", sizes: "192x192"}]
        }
      ]
    }

    conn
    |> put_resp_content_type("application/manifest+json")
    |> put_resp_header("cache-control", "public, max-age=3600")
    |> send_resp(200, Jason.encode!(manifest))
  end

  @service_worker """
  // Plausible Plus: service worker. Pages always come from the network;
  // only when there is no connection a small offline page is shown.
  const OFFLINE = `<!doctype html><html lang="en"><head><meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#09090b"><title>Plausible · Offline</title>
  <style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
  font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Inter,sans-serif;background:#fafafa;color:#18181b;text-align:center;padding:24px}
  @media (prefers-color-scheme:dark){body{background:#09090b;color:#f4f4f5}p{color:#a1a1aa}}
  h1{font-size:18px;margin:16px 0 4px}p{font-size:14px;color:#71717a;margin:0 0 20px}
  button{font:inherit;font-size:14px;font-weight:500;border:0;border-radius:6px;padding:10px 14px;background:#4f46e5;color:#fff}</style></head>
  <body><div><img src="/images/plus/icon-192.png" width="56" height="56" alt="" style="border-radius:12px">
  <h1>You are offline</h1><p>Plausible needs a connection to show your stats.</p>
  <button onclick="location.reload()">Try again</button></div></body></html>`;

  self.addEventListener("install", (event) => {
    event.waitUntil(caches.open("plausible-plus-v1").then((c) => c.add("/images/plus/icon-192.png")));
    self.skipWaiting();
  });

  self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

  self.addEventListener("fetch", (event) => {
    const req = event.request;
    if (req.mode === "navigate") {
      event.respondWith(
        fetch(req).catch(() => new Response(OFFLINE, { headers: { "Content-Type": "text/html; charset=utf-8" } }))
      );
    } else if (req.url.endsWith("/images/plus/icon-192.png")) {
      event.respondWith(fetch(req).catch(() => caches.match(req)));
    }
  });
  """

  def service_worker(conn, _params) do
    conn
    |> put_resp_content_type("application/javascript")
    |> put_resp_header("cache-control", "no-cache")
    |> put_resp_header("service-worker-allowed", "/")
    |> send_resp(200, @service_worker)
  end
end
