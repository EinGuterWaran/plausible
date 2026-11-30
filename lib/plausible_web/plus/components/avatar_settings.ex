defmodule PlausibleWeb.Plus.Components.AvatarSettings do
  @moduledoc """
  Plausible Plus: "Profile picture" tile on Account settings -> Preferences,
  built from Plausible's own tile and button components.
  """
  use Phoenix.Component

  import PlausibleWeb.Components.Generic

  attr(:conn, :any, required: true)
  attr(:user, :any, required: true)

  def avatar_tile(assigns) do
    uploaded? = PlausiblePlus.Avatars.uploaded?(assigns.user)
    # cache-busting so a new picture shows right away on this page
    src = Plausible.Auth.User.profile_img_url(assigns.user) <> "?v=#{System.system_time(:second)}"

    assigns =
      assign(assigns,
        uploaded?: uploaded?,
        src: src,
        csrf: Plug.CSRFProtection.get_csrf_token()
      )

    ~H"""
    <.tile>
      <:title>
        <a id="update-avatar">Profile picture</a>
      </:title>
      <:subtitle>
        {if @uploaded?,
          do: "Shown next to your name in Plausible.",
          else: "Currently taken from Gravatar. Upload a picture to use your own."}
      </:subtitle>

      <div class="flex items-center gap-x-5">
        <img src={@src} class="size-16 rounded-full object-cover bg-gray-100 dark:bg-gray-800" />

        <form
          action="/plus/settings/avatar"
          method="post"
          enctype="multipart/form-data"
          class="flex flex-col sm:flex-row sm:items-center gap-3"
        >
          <input type="hidden" name="_csrf_token" value={@csrf} />
          <input
            type="file"
            name="avatar[file]"
            accept="image/png,image/jpeg,image/webp,image/gif"
            required
            class="block text-sm text-gray-700 dark:text-gray-300 file:mr-3 file:rounded-md file:border-0 file:bg-gray-100 dark:file:bg-gray-700 file:px-3 file:py-2 file:text-sm file:font-medium file:text-gray-800 dark:file:text-gray-100 hover:file:bg-gray-200 dark:hover:file:bg-gray-600 file:cursor-pointer"
          />
          <.button type="submit" mt?={false}>
            Upload
          </.button>
        </form>
      </div>

      <form :if={@uploaded?} action="/plus/settings/avatar/delete" method="post" class="mt-4">
        <input type="hidden" name="_csrf_token" value={@csrf} />
        <.button type="submit" theme="secondary" mt?={false}>
          Remove picture
        </.button>
      </form>

      <p class="mt-3 text-xs text-gray-500 dark:text-gray-400">
        PNG, JPEG, WebP or GIF, at most 2 MB. A square picture works best.
      </p>
    </.tile>
    """
  end
end
