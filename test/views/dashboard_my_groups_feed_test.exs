defmodule Bonfire.UI.Groups.DashboardMyGroupsFeedTest do
  @moduledoc """
  My groups in the dashboard's feed widget: a member who chooses it as the dashboard's feed sees their groups' posts at the end of the dashboard, and its tab stays while another tab is open.

  The feed's query is covered in `Bonfire.Classify.GroupFeedPresetsTest`; the default feed's tab and the dropdown in `Bonfire.UI.Me.DashboardSettingsTest`.
  """
  use Bonfire.UI.Groups.ConnCase, async: false
  @moduletag :ui

  alias Bonfire.Classify.Categories
  alias Bonfire.Classify.Simulate

  # open and public, since a group made with no dimensions reviews joins and would leave the join a request
  @open_group %{
    membership: "open",
    visibility: "global",
    participation: "anyone",
    default_content_visibility: "public"
  }

  setup do
    Process.put([:bonfire, :feed_live_update_many_preload_mode], :inline)
    Process.put(:federating, false)

    account = fake_account!()
    me = fake_user!(account)
    owner = fake_user!()

    group_a = Simulate.fake_group!(owner, Map.put(@open_group, :name, "Dashboard Joined Group"))
    group_b = Simulate.fake_group!(owner, Map.put(@open_group, :name, "Dashboard Other Group"))

    {:ok, _} = Categories.join_group(me, group_a)
    assert Categories.member?(me, group_a)

    Simulate.fake_post_in_group!(owner, group_a, "<p>A post in my dashboard group</p>")
    Simulate.fake_post_in_group!(owner, group_b, "<p>A post in the other dashboard group</p>")

    # keep the user each put returns, as settings are preloaded on it
    {:ok, %{__context__: %{current_user: me}}} =
      Bonfire.Common.Settings.put([Bonfire.Web.Views.DashboardLive, :include, :feed], true,
        current_user: me
      )

    %{account: account, me: me}
  end

  defp default_my_groups(me) do
    {:ok, %{__context__: %{current_user: me}}} =
      Bonfire.Common.Settings.put([Bonfire.UI.Social.WidgetFeedLive, :feed], :my_groups,
        current_user: me
      )

    me
  end

  test "a member whose dashboard feed is My groups sees their groups' posts on the dashboard", %{
    account: account,
    me: me
  } do
    me = default_my_groups(me)

    conn(user: me, account: account)
    |> visit("/dashboard")
    |> wait_async()
    |> assert_has("[data-widget-id=feed] article", text: "A post in my dashboard group")
    |> assert_has("[data-widget-id=feed] [data-role=published_in]",
      text: "Dashboard Joined Group"
    )
    |> refute_has("[data-widget-id=feed] article", text: "A post in the other dashboard group")
    |> assert_has("[data-widget-id=feed] #feed-tab-my_groups[aria-current=page]")
  end

  # as the community flavour sets it
  test "with no feed chosen, the dashboard's feed is the flavour's default, eg. My groups", %{
    account: account,
    me: me
  } do
    Process.put([:bonfire_ui_social, Bonfire.UI.Social.WidgetFeedLive, :feed], :my_groups)

    conn(user: me, account: account)
    |> visit("/dashboard")
    |> wait_async()
    |> assert_has("[data-widget-id=feed] #feed-tab-my_groups[aria-current=page]")
    |> assert_has("[data-widget-id=feed] article", text: "A post in my dashboard group")
  end

  test "the My groups tab stays when another tab is open", %{account: account, me: me} do
    me = default_my_groups(me)

    conn(user: me, account: account)
    |> visit("/dashboard?feed=local")
    |> wait_async()
    |> assert_has("[data-widget-id=feed] #feed-tab-local[aria-current=page]")
    |> assert_has("[data-widget-id=feed] a#feed-tab-my_groups[href='/dashboard?feed=my_groups']")
  end

  test "choosing My groups in the dashboard settings puts it on the dashboard", %{
    account: account,
    me: me
  } do
    # another feed chosen first: with none, the widget shows the first of the viewer's feeds, which in some flavours is My groups
    {:ok, %{__context__: %{current_user: me}}} =
      Bonfire.Common.Settings.put([Bonfire.UI.Social.WidgetFeedLive, :feed], :local,
        current_user: me
      )

    conn(user: me, account: account)
    |> visit("/dashboard")
    |> wait_async()
    |> refute_has("[data-widget-id=feed] #feed-tab-my_groups")
    |> visit("/settings/user/dashboard")
    |> click_button("[data-role=widget_row][data-widget-id=feed] [data-role=open_modal]", "")
    # by its selector, not within the sheet: `within` hides the form the select belongs to
    |> PhoenixTest.select(
      "[data-role=widget_options] select",
      "Feed shown on the dashboard",
      option: "My groups"
    )
    |> visit("/dashboard")
    |> wait_async()
    |> assert_has("[data-widget-id=feed] #feed-tab-my_groups[aria-current=page]")
    |> assert_has("[data-widget-id=feed] article", text: "A post in my dashboard group")
  end

  test "a member of no group with My groups as default sees the generic empty feed" do
    account = fake_account!()
    loner = fake_user!(account)

    {:ok, %{__context__: %{current_user: loner}}} =
      Bonfire.Common.Settings.put([Bonfire.Web.Views.DashboardLive, :include, :feed], true,
        current_user: loner
      )

    loner = default_my_groups(loner)

    # the setup's posts are public: only membership keeps them out
    conn(user: loner, account: account)
    |> visit("/dashboard")
    |> wait_async()
    |> assert_has("[data-widget-id=feed] #feed-tab-my_groups[aria-current=page]")
    |> assert_has("[data-widget-id=feed] [data-id=feed]")
    # no custom empty state: the feed ends as any empty feed does (with a time limit, its "Last N days" line rather than `EmptyFeed`)
    |> refute_has("[data-widget-id=feed] article")
  end
end
