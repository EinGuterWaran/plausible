defmodule PlausibleWeb.Plus.Components.Pwa do
  @moduledoc "Plausible Plus: head tags that make Plausible installable as an app."
  use Phoenix.Component

  attr(:embedded, :boolean, default: false)

  def head_tags(assigns) do
    ~H"""
    <link rel="manifest" href="/manifest.webmanifest" />
    <meta name="theme-color" content="#fafafa" media="(prefers-color-scheme: light)" />
    <meta name="theme-color" content="#09090b" media="(prefers-color-scheme: dark)" />
    <meta name="mobile-web-app-capable" content="yes" />
    <meta name="apple-mobile-web-app-capable" content="yes" />
    <meta name="apple-mobile-web-app-title" content="Plausible" />
    <meta name="apple-mobile-web-app-status-bar-style" content="default" />
    <script :if={!@embedded}>
      if ("serviceWorker" in navigator) {
        window.addEventListener("load", function () {
          navigator.serviceWorker.register("/sw.js", { scope: "/" }).catch(function () {});
        });
      }
    </script>
    """
  end
end
