defmodule Bonfire.UI.Groups.GroupShelfTileLive do
  @moduledoc "A tile of `Bonfire.UI.Groups.GroupShelfLive`: a link, or with a `select_target` a button that switches the posts in place."
  use Bonfire.UI.Common.Web, :stateless_component

  alias Bonfire.UI.Groups.ExploreLive

  prop tile_id, :string, required: true
  @doc "`:feed` or `:feed_all`"
  prop view, :atom, default: :feed
  @doc "The group whose posts it shows, nil for the whole feed"
  prop group_id, :string, default: nil
  prop title, :string, default: nil
  prop selected, :boolean, default: false
  @doc "The component to send `select_updates` to"
  prop select_target, :any, default: nil

  slot default, required: true

  defp tile_class(selected?) do
    [
      "flex w-20 flex-col items-center gap-1.5 rounded-box px-1 py-2 text-center text-xs transition-colors focus-visible:outline focus-visible:outline-2",
      if(selected?,
        do: "bg-fill-strong font-medium text-base-content",
        else: "text-muted hover:bg-fill hover:text-base-content"
      )
    ]
  end

  # the `ScrollRow` hook looks for "page"
  defp current(true), do: "page"
  defp current(_), do: nil
end
