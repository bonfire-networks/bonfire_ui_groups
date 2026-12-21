defmodule Bonfire.UI.Groups.GroupShelfLive do
  @moduledoc "The tiles above the updates from groups. Both feeds always show, since the \"Groups page opens on\" setting only picks the starting one."
  use Bonfire.UI.Common.Web, :stateless_component

  prop groups, :list, default: []
  @doc "The group whose posts show, nil for a whole feed"
  prop selected_id, :string, default: nil
  @doc "`:feed` or `:feed_all`"
  prop view, :atom, default: :feed

  @doc "Set to switch the posts in place instead of linking, see `Bonfire.UI.Groups.GroupShelfTileLive`"
  prop select_target, :any, default: nil

  defp feeds, do: [feed: l("My groups"), feed_all: l("All groups")]
end
