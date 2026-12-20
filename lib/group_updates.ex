defmodule Bonfire.UI.Groups.GroupUpdates do
  @moduledoc "The group tiles and feed filters shared by the /groups page and its dashboard widget, so both show the same groups and posts."
  use Bonfire.Common.Utils

  alias Bonfire.Classify.Categories

  @doc "The preset of an updates view: `:feed` (the reader's groups) or `:feed_all` (every group)."
  def feed_name(:feed), do: :my_groups
  def feed_name(_feed_all), do: :known_groups

  @doc "The reader's groups, from the ids they joined: in the sidebar's order, then the unpinned ones."
  def list_groups(user, %MapSet{} = joined_group_ids) do
    if Enum.empty?(joined_group_ids) do
      []
    else
      order =
        maybe_apply(Bonfire.Social.Pins, :sidebar_pinned_object_ids, [user], fallback_return: [])
        |> Enum.with_index()
        |> Map.new()

      %{edges: groups} =
        Categories.list_joined_groups(user,
          ids: joined_group_ids,
          limit: MapSet.size(joined_group_ids)
        )

      # integers sort before atoms, so unpinned groups go last
      Enum.sort_by(groups, &Map.get(order, id(&1), :unpinned))
    end
  end

  @doc "The outboxes of the reader's groups and their topics, for `joined_filters/2`."
  def joined_outbox_ids(user, origin \\ nil),
    do: Bonfire.Common.Repo.all(Categories.group_outbox_ids_query({:joined, user}, origin))

  @doc """
  The `{feed_filters, runtime_filters}` of the reader's groups, from `joined_outbox_ids/2`. `origin` (`:local`, `:remote` or nil) is where the groups are hosted.

  The outboxes are runtime filters, worked out for this reader, so saving the feed can't keep them. With none, `:joined` shows nothing, as empty `feed_ids` would be dropped and leave the feed unscoped.

      iex> Bonfire.UI.Groups.GroupUpdates.joined_filters(["01OUTBOX"], :local)
      {%{in_groups: [:joined, :local]}, %{in_groups: [:feed_ids], feed_ids: ["01OUTBOX"]}}

      iex> Bonfire.UI.Groups.GroupUpdates.joined_filters([], nil)
      {%{in_groups: [:joined]}, nil}
  """
  def joined_filters(outbox_ids, origin \\ nil)
  def joined_filters([], origin), do: {joined_filter(origin), nil}

  def joined_filters(outbox_ids, origin),
    do: {joined_filter(origin), %{in_groups: [:feed_ids], feed_ids: outbox_ids}}

  defp joined_filter(origin), do: %{in_groups: Enum.reject([:joined, origin], &is_nil/1)}

  @doc "The `{feed_filters, runtime_filters}` of one group and its topics. `group` must be one of the reader's (see `list_groups/2`)."
  def group_filters(group, user) do
    topics = Categories.list_topics_for_groups([group], current_user: user)

    joined_filters(Categories.group_feed_ids(group, Map.get(topics, id(group), [])))
  end

  @doc """
  The `{feed_filters, runtime_filters}` of every group.

      iex> Bonfire.UI.Groups.GroupUpdates.all_filters(nil)
      {%{}, nil}

      iex> Bonfire.UI.Groups.GroupUpdates.all_filters(:remote)
      {%{in_groups: [:all, :remote]}, nil}
  """
  def all_filters(origin \\ nil)
  def all_filters(nil), do: {%{}, nil}
  def all_filters(origin), do: {%{in_groups: [:all, origin]}, nil}
end
