defmodule Bonfire.UI.Groups.WidgetGroupUpdatesLive do
  @moduledoc """
  The updates of the /groups page as a widget: a tile switches the posts in place, so the reader stays on the page the widget is on. Empty for someone in no group.
  """
  use Bonfire.UI.Common.Web, :stateful_component

  alias Bonfire.Classify.Categories
  alias Bonfire.UI.Groups.ExploreLive
  alias Bonfire.UI.Groups.GroupUpdates

  @widget_id "group_updates_widget"

  # not "Groups", which is the name of `WidgetGroupsCarouselLive` in the list of widgets to add
  declare_widget(l("Group updates"),
    id: :group_updates,
    width: :wide,
    current_user_required: true,
    props: [id: @widget_id],
    skeleton: :feed,
    description: l("What's new in their groups"),
    empty_note: l("Shows once groups have posts")
  )

  data groups, :list, default: nil
  data view, :atom, default: :feed
  data selected_id, :string, default: nil
  data feed_filters, :map, default: %{}
  data runtime_filters, :map, default: nil
  # part of the feed's id, so joining or leaving reloads it
  data joined_version, :integer, default: 0

  @doc "Refreshes the widget's groups, if it's on the page."
  def joined_groups_changed,
    do: maybe_send_update(__MODULE__, @widget_id, joined_groups_changed: true)

  def update(%{joined_groups_changed: true}, socket) do
    %{view: view, selected_id: selected_id, joined_version: version} = socket.assigns
    socket = socket |> assign(joined_version: version + 1) |> assign_groups()

    # back to the reader's groups when the one on show was left
    {:ok, assign_updates(socket, view, find_group(socket, selected_id))}
  end

  def update(assigns, socket) do
    socket = assign(socket, assigns)

    # loaded once: the page re-rendering must not reset the chosen tile
    if is_nil(socket.assigns.groups),
      do: {:ok, socket |> assign_groups() |> assign_updates(:feed, nil)},
      else: {:ok, socket}
  end

  def handle_event("select_updates", params, socket) do
    view = if params["view"] == "feed_all", do: :feed_all, else: :feed

    # the id comes from the browser, so only the reader's own groups are accepted
    {:noreply, assign_updates(socket, view, find_group(socket, params["group"]))}
  end

  defp find_group(socket, group_id), do: Enum.find(socket.assigns.groups, &(id(&1) == group_id))

  defp assign_groups(socket) do
    user = current_user(socket)

    assign(socket,
      groups: GroupUpdates.list_groups(user, MapSet.new(Categories.joined_group_ids(user)))
    )
  end

  defp assign_updates(%{assigns: %{groups: []}} = socket, _view, _group), do: socket

  defp assign_updates(socket, view, group) do
    user = current_user(socket)

    {feed_filters, runtime_filters} =
      cond do
        group -> GroupUpdates.group_filters(group, user)
        view == :feed_all -> GroupUpdates.all_filters()
        true -> GroupUpdates.joined_filters(GroupUpdates.joined_outbox_ids(user))
      end

    assign(socket,
      view: view,
      selected_id: id(group),
      feed_filters: feed_filters,
      runtime_filters: runtime_filters
    )
  end

  # a new id makes the feed load again
  defp feed_component_id(id, :feed, nil, joined_version), do: "#{id}_feed_#{joined_version}"
  defp feed_component_id(id, view, selected_id, _), do: "#{id}_#{selected_id || view}"
end
