defmodule Bonfire.UI.Groups.DashboardGroupUpdatesWidgetTest do
  @moduledoc """
  The updates of the /groups page as a dashboard widget: its tiles switch the posts without leaving the dashboard.

  The page itself is covered in `Bonfire.UI.Groups.GroupsActivityViewTest`.
  """
  use Bonfire.UI.Groups.ConnCase, async: false
  @moduletag :ui

  alias Bonfire.Classify.Categories
  alias Bonfire.Classify.Simulate

  doctest Bonfire.UI.Groups.GroupUpdates

  # open and public, since a group made with no dimensions reviews joins and would leave the join a request
  @open_group %{
    membership: "open",
    visibility: "global",
    participation: "anyone",
    default_content_visibility: "public"
  }

  @widget "[data-widget-id=group_updates]"

  setup do
    Process.put([:bonfire, :feed_live_update_many_preload_mode], :inline)
    Process.put(:federating, false)
    Process.put([:bonfire, :default_pagination_limit], 10)

    account = fake_account!()
    me = fake_user!(account)
    owner = fake_user!()

    [group_a, group_b, group_c] =
      for name <- ["First Joined Group", "Second Joined Group", "Other Group"] do
        group = Simulate.fake_group!(owner, Map.put(@open_group, :name, name))
        Simulate.fake_post_in_group!(owner, group, "<p>A post in #{name}</p>")
        group
      end

    {:ok, _} = Categories.join_group(me, group_a)
    {:ok, _} = Categories.join_group(me, group_b)

    %{account: account, me: me, owner: owner, group_a: group_a, group_c: group_c}
  end

  defp add_widget(user) do
    {:ok, %{__context__: %{current_user: user}}} =
      Bonfire.Common.Settings.put(
        [Bonfire.Web.Views.DashboardLive, :include, :group_updates],
        true,
        current_user: user
      )

    user
  end

  defp visit_dashboard(user, account) do
    conn(user: user, account: account)
    |> visit("/dashboard")
    |> wait_async()
  end

  test "isn't on the dashboard until it's added", %{account: account, me: me} do
    me
    |> visit_dashboard(account)
    |> refute_has("#{@widget} #group-shelf")
  end

  test "starts on the posts of my groups, with no Directory or New group button", %{
    account: account,
    me: me,
    group_a: group_a,
    group_c: group_c
  } do
    me
    |> add_widget()
    |> visit_dashboard(account)
    |> assert_has("#{@widget} [data-role=widget-heading]", text: "Group updates")
    |> assert_has("#{@widget} #group-shelf-feed[aria-current=page]", text: "My groups")
    |> assert_has("#{@widget} #group-shelf-#{id(group_a)}", text: "First Joined Group")
    |> refute_has("#{@widget} #group-shelf-#{id(group_c)}")
    |> assert_has("#{@widget} article", text: "A post in First Joined Group")
    |> assert_has("#{@widget} article", text: "A post in Second Joined Group")
    |> refute_has("#{@widget} article", text: "A post in Other Group")
    |> refute_has("#{@widget} #groups-view-link")
    |> refute_has("#{@widget} #groups-create-header")
  end

  test "its tiles switch the posts and stay on the dashboard", %{
    account: account,
    me: me,
    group_a: group_a
  } do
    me
    |> add_widget()
    |> visit_dashboard(account)
    |> click_button("#group-shelf-#{id(group_a)}", "First Joined Group")
    |> wait_async()
    |> assert_path("/dashboard")
    |> assert_has("#{@widget} #group-shelf-#{id(group_a)}[aria-current=page]")
    |> assert_has("#{@widget} article", text: "A post in First Joined Group")
    |> refute_has("#{@widget} article", text: "A post in Second Joined Group")
    |> click_button("#group-shelf-feed_all", "All groups")
    |> wait_async()
    |> assert_has("#{@widget} #group-shelf-feed_all[aria-current=page]")
    |> assert_has("#{@widget} article", text: "A post in Other Group")
    |> click_button("#group-shelf-feed", "My groups")
    |> wait_async()
    |> assert_path("/dashboard")
    |> assert_has("#{@widget} article", text: "A post in Second Joined Group")
    |> refute_has("#{@widget} article", text: "A post in Other Group")
  end

  test "shows nothing to a member of no group" do
    account = fake_account!()

    fake_user!(account)
    |> add_widget()
    |> visit_dashboard(account)
    |> assert_has(@widget)
    |> refute_has("#{@widget} [data-role=widget]")
  end

  defp visit_with_feed_widget(me, account) do
    Process.put([:bonfire_ui_social, Bonfire.UI.Social.WidgetFeedLive, :feed], :my_groups)

    {:ok, %{__context__: %{current_user: me}}} =
      Bonfire.Common.Settings.put([Bonfire.Web.Views.DashboardLive, :include, :feed], true,
        current_user: me
      )

    me
    |> add_widget()
    |> visit_dashboard(account)
  end

  # feeds load during the render in tests, so a shared post id would crash the page
  test "shows beside the Feed widget on the same posts", %{account: account, me: me} do
    me
    |> visit_with_feed_widget(account)
    |> assert_has("[data-widget-id=feed] article", text: "A post in First Joined Group")
    |> assert_has("#{@widget} article", text: "A post in First Joined Group")
    |> delete_post("A post in First Joined Group", me)
    |> refute_has("article", text: "A post in First Joined Group", timeout: 3000)
    |> assert_has("[data-widget-id=feed] article", text: "A post in Second Joined Group")
    |> assert_has("#{@widget} article", text: "A post in Second Joined Group")
  end

  test "its new activities button reveals only its own posts beside the Feed widget", %{
    account: account,
    me: me,
    owner: owner,
    group_a: group_a
  } do
    session = visit_with_feed_widget(me, account)
    Simulate.fake_post_in_group!(owner, group_a, "<p>A new post</p>")

    session
    |> assert_has("#{@widget} #group_updates_show_fresh", timeout: 3000)
    |> unwrap(fn view ->
      [stream] = page_attributes(view, "#{@widget} [data-id=feed_activity_list]", "id")
      [click] = page_attributes(view, "#group_updates_show_fresh", "phx-click")

      [["show", %{"to" => revealed}] | _] = Jason.decode!(click)
      assert revealed == ~s([id="#{stream}"] .fresh_hidden)
      Phoenix.LiveViewTest.render(view)
    end)
  end

  defp page_attributes(view, selector, attribute) do
    Phoenix.LiveViewTest.render(view)
    |> Floki.parse_document!()
    |> Floki.attribute(selector, attribute)
  end

  # only the broadcast a deletion sends
  defp delete_post(session, text, me) do
    unwrap(session, fn view ->
      [entry] =
        Phoenix.LiveViewTest.render(view)
        |> Floki.parse_document!()
        |> Floki.find("[data-widget-id=feed] .activity_wrapper")
        |> Enum.filter(&(Floki.text(&1) =~ text))

      ["fa_" <> activity_id] = Floki.attribute(entry, "id")

      Bonfire.UI.Groups.GroupUpdates.joined_outbox_ids(me)
      |> Bonfire.Social.LivePush.hide_live(activity_id)

      Phoenix.LiveViewTest.render(view)
    end)
  end

  # what the sidebar's menu and the join buttons send to the page (`Bonfire.UI.Groups.LiveHandler`)
  defp membership_changed(session, group, member?) do
    session
    |> unwrap(fn view ->
      send(view.pid, {{Bonfire.UI.Groups, :joined_groups_changed}, {id(group), member?}})
      Phoenix.LiveViewTest.render(view)
    end)
    |> wait_async()
  end

  test "leaving the group on show goes back to my groups, without its tile and posts", %{
    account: account,
    me: me,
    group_a: group_a
  } do
    session =
      me
      |> add_widget()
      |> visit_dashboard(account)
      |> click_button("#group-shelf-#{id(group_a)}", "First Joined Group")
      |> wait_async()

    {:ok, _} = Categories.leave_group(me, group_a)

    session
    |> membership_changed(group_a, false)
    |> refute_has("#{@widget} #group-shelf-#{id(group_a)}")
    |> assert_has("#{@widget} #group-shelf-feed[aria-current=page]")
    |> assert_has("#{@widget} article", text: "A post in Second Joined Group")
    |> refute_has("#{@widget} article", text: "A post in First Joined Group")
  end

  test "joining a group adds its tile and posts", %{account: account, me: me, group_c: group_c} do
    session = me |> add_widget() |> visit_dashboard(account)

    {:ok, _} = Categories.join_group(me, group_c)

    session
    |> membership_changed(group_c, true)
    |> assert_has("#{@widget} #group-shelf-#{id(group_c)}", text: "Other Group")
    |> assert_has("#{@widget} article", text: "A post in Other Group")
  end
end
