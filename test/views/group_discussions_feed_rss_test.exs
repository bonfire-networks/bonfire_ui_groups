defmodule Bonfire.UI.Groups.GroupDiscussionsFeedRSSTest do
  @moduledoc """
  The RSS and Atom feed a group page offers, `/feed/recent_discussions/<group username>/feed.rss`, holds the group's discussions and its subtopics', and nothing from elsewhere on the instance.

  It also has to be loaded from the group's own feeds (an index lookup on the feed id), because a feed with no scope reads the newest activities of the whole instance and times out on a big one.
  """
  use Bonfire.UI.Groups.ConnCase, async: System.get_env("TEST_UI_ASYNC") != "no"
  @moduletag :ui
  @moduletag :backend

  alias Bonfire.Classify.Simulate
  alias Bonfire.Common.Repo

  defp discussions_path(group, format),
    do: "/feed/recent_discussions/#{group.character.username}/feed.#{format}"

  setup do
    creator = fake_user!()
    opts = %{visibility: "global", default_content_visibility: "public"}

    group = Simulate.fake_group!(creator, opts)
    other_group = Simulate.fake_group!(creator, opts)
    subtopic = Simulate.fake_category!(creator, group, Map.put(opts, :type, :topic))

    Simulate.fake_post_in_group!(creator, group, "<p>post in the group</p>")
    Simulate.fake_post_in_group!(creator, subtopic, "<p>post in the subtopic</p>")
    Simulate.fake_post_in_group!(creator, other_group, "<p>post in another group</p>")

    {:ok, _} =
      Bonfire.Posts.publish(
        current_user: creator,
        post_attrs: %{post_content: %{html_body: "<p>unrelated public post</p>"}},
        boundary: "public"
      )

    %{group: group, creator: creator}
  end

  for format <- ["rss", "atom"] do
    test "the group's #{format} discussions feed holds its posts and its subtopics' only", %{
      group: group
    } do
      conn = get(conn(), discussions_path(group, unquote(format)))
      assert conn.status == 200
      body = conn.resp_body

      assert body =~ "post in the group"
      assert body =~ "post in the subtopic"
      refute body =~ "post in another group"
      refute body =~ "unrelated public post"
    end
  end

  test "the group's discussions feed query is read from the group's feed ids by index", %{
    group: group
  } do
    feed_ids = Bonfire.Classify.Categories.group_feed_ids_with_subtopics(group, [])
    assert length(feed_ids) == 2

    query =
      Bonfire.Social.FeedLoader.feed(:recent_discussions, %{}, feed_ids: feed_ids, return: :query)

    {sql, params} = Repo.to_sql(:all, query)

    # a test table is so small that a scan is always cheapest, so the scan is disabled to ask whether the query CAN use the index
    plan =
      Repo.transaction(fn ->
        Repo.query!("SET LOCAL enable_seqscan = off")
        %{rows: rows} = Repo.query!("EXPLAIN " <> sql, params)
        Enum.map_join(rows, "\n", &List.first/1)
      end)
      |> elem(1)

    assert plan =~ "bonfire_data_social_feed_publish_feed_id_index",
           "expected a lookup on the feed id index, got:\n#{plan}"
  end
end
