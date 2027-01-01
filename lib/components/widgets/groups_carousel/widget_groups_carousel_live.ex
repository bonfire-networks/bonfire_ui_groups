defmodule Bonfire.UI.Groups.WidgetGroupsCarouselLive do
  @moduledoc """
  This instance's own groups that guests can see (federated ones left out), as rows or, with its layout setting, a carousel of Explore cards. Uses the groups directory's boundary-checked query; renders nothing when there are none.
  """
  use Bonfire.UI.Common.Web, :stateful_component

  alias Bonfire.Common.Cache

  # "Groups" takes the domain of an extension that already translates it; a stable id, as the guest home's links and tests point at it
  declare_widget(l("Groups", [], nil, :bonfire_ui_common),
    id: :groups,
    width: :wide,
    props: [id: "guest_groups_widget", title: l("Groups", [], nil, :bonfire_ui_common)],
    settings: Bonfire.UI.Common.WidgetLayoutLive,
    skeleton: :cards,
    description: l("The groups people can join"),
    empty_note: l("Shows once there is a group")
  )

  @doc "The layout the viewer chose: `\"carousel\"`, else `\"stacked\"` (rows)."
  def layout(context),
    do: Bonfire.UI.Common.WidgetLayoutLive.layout(__MODULE__, context, "stacked")

  prop title, :string, default: nil
  prop subtitle, :string, default: nil

  # five rows, a short list next to other widgets; "View all" leads to the rest
  @limit 5
  # guests all see the same list, so it's cached briefly like the other guest-page loaders; new groups show up within this window
  @guest_cache_ttl 1_000 * 60 * 10

  def update(assigns, socket) do
    socket = assign(socket, assigns)
    {groups, previews} = list_groups(current_user(assigns(socket)))

    {:ok, assign(socket, groups: groups, previews: previews)}
  end

  defp list_groups(nil), do: list_guest_groups()

  defp list_groups(current_user),
    do:
      Bonfire.UI.Groups.ExploreLive.list_groups_with_previews(current_user,
        limit: @limit,
        topics: false,
        local: true,
        faces: true
      )

  @doc "The local groups guests can see, with card previews, cached for all guests. Pass the standard `:cache` opt (`cache: :reset`) to bust it."
  def list_guest_groups(opts \\ []) do
    Cache.maybe_apply_cached(
      &Bonfire.UI.Groups.ExploreLive.list_groups_with_previews/2,
      [nil, [limit: @limit, topics: false, local: true, faces: true]],
      opts
      |> Keyword.put_new(:expire, @guest_cache_ttl)
      # a failed load shows no groups (the widget hides), instead of taking the page down
      |> Keyword.put(:guard, true)
      |> Keyword.put(:fallback, {[], %{}})
    )
  end
end
