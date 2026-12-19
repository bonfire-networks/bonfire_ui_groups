defmodule Bonfire.UI.Groups.GroupShelfLive do
  @moduledoc "The tiles above the /groups updates: both feeds, then each of the reader's groups. Both feeds always show, since the \"Groups page opens on\" setting only picks the starting one."
  use Bonfire.UI.Common.Web, :stateless_component

  alias Bonfire.UI.Groups.ExploreLive

  prop groups, :list, default: []
  @doc "The group whose posts show, nil for a whole feed"
  prop selected_id, :string, default: nil
  @doc "`:feed` or `:feed_all`"
  prop view, :atom, default: :feed

  defp feeds, do: [feed: l("My groups"), feed_all: l("All groups")]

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
