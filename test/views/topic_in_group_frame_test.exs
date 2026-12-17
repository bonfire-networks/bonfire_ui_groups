defmodule Bonfire.UI.Groups.TopicInGroupFrameTest do
  @moduledoc """
  A topic inside a group keeps its own URL (`/<group>/topic/<topic>`) but opens inside the group frame: the group header, and the topic chips with that topic selected; the selected chip opens the topic's actions (follow, notifications, settings), so there's no separate topic header. The chips switch by live patch within `GroupLive`, so only what is under them changes, and they behave like a filter on the group.

  `/+<topic>` (`CategoryLive`) for a topic that belongs to a group redirects to the in-group URL, so a topic has one page. A top-level topic, with no group, keeps the full topic header.
  """
  use Bonfire.UI.Groups.ConnCase, async: false
  @moduletag :ui

  alias Bonfire.Classify.Simulate

  @current_chip "[data-id=group_topics] [data-role=group-topic-current]"
  @topic_menu "[data-id=group_topics] [id^=group-topic-menu-][id$=_panel]"

  doctest Bonfire.UI.Groups.GroupLive, only: [group_settings?: 2, discussions_tabs?: 2]

  setup do
    Process.put(:federating, false)
    account = fake_account!()
    creator = fake_user!(account)

    group =
      Simulate.fake_group!(creator, %{
        name: "Reading together",
        membership: "open",
        visibility: "global"
      })

    topic =
      Simulate.fake_category!(creator, group, %{
        name: "Reading notes",
        type: :topic,
        summary: "Passages worth discussing."
      })

    sibling = Simulate.fake_category!(creator, group, %{name: "Book club", type: :topic})

    %{account: account, creator: creator, group: group, topic: topic, sibling: sibling}
  end

  defp group_path(group), do: Bonfire.Common.URIs.path(group)

  defp topic_path(group, topic),
    do: group_path(group) <> "/topic/" <> topic.character.username

  defp as_creator(ctx), do: conn(user: ctx.creator, account: ctx.account)

  describe "the frame" do
    test "a topic opens inside the group frame, with its chip selected", ctx do
      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.topic))
      |> assert_has("[data-id=group_hero] h1", text: "Reading together")
      |> assert_has("#{@current_chip}[aria-current=page]", text: "Reading notes")
      |> refute_has("[data-id=group_topics] #group-topic-all[aria-current=page]")
      # and its sibling topics
      |> assert_has("[data-id=group_topics] #group-topic-link-#{id(ctx.sibling)}",
        text: "Book club"
      )
    end

    test "the selected chip names the topic and opens its follow action, with no separate topic header",
         ctx do
      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.topic))
      |> assert_has("#{@current_chip}[aria-current=page]", text: "Reading notes")
      |> assert_has("#{@topic_menu} [data-id=unfollow]", text: "Unfollow topic")
      |> refute_has("[data-id=topic_subheader]")
      |> refute_has("#topic-parent-banner")
    end

    # "Get latest activities" fetches a remote actor's outbox, so a topic made here has none to offer (the mirrored topic's is in `TopicOutboxFetchUITest`)
    test "a local topic's chip menu has no \"Get latest activities\"", ctx do
      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.topic))
      |> assert_has("#{@topic_menu} [data-id=unfollow]", text: "Unfollow topic")
      |> refute_has("#{@topic_menu} [phx-click='Bonfire.Me.Users:fetch_outbox']")
    end

    test "moderators get the topic's settings in the chip menu; members don't", ctx do
      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.topic))
      |> assert_has("#{@topic_menu} [aria-label='Edit topic']")

      member_account = fake_account!()
      member = fake_user!(member_account)
      {:ok, _} = Bonfire.Classify.Categories.join_group(member, ctx.group)

      conn(user: member, account: member_account)
      |> visit(topic_path(ctx.group, ctx.topic))
      |> assert_has(@current_chip, text: "Reading notes")
      |> refute_has("#{@topic_menu} [aria-label='Edit topic']")
    end
  end

  describe "the topic's address" do
    @hero "[data-id=group_hero]"
    @topic_info "[data-role=group-topic-info]"

    # the hero shows the full address only when the instance federates
    setup do
      Process.put(:federating, true)
      :ok
    end

    # no prefix is shown, and the copy entries add `!` or `@`
    defp address(thing), do: Bonfire.Me.Characters.display_username(thing, true, nil, "")

    # the visible text may break before the host (`<wbr>`), so the handle and the host are checked apart
    defp shows_address(session, scope, address) do
      [handle, host] = String.split(address, "@", parts: 2)

      session
      |> assert_has("#{scope} [data-role=group-address]", text: handle)
      |> assert_has("#{scope} [data-role=group-address]", text: "@#{host}")
    end

    defp copy_entry(scope, form, address),
      do:
        "#{scope} [data-role=group-address-copy][phx-hook=Copy][data-clipboard-text='#{form}#{address}']"

    test "the hero keeps the group's address, and the topic's is under the tabs", ctx do
      group_address = address(ctx.group)
      topic_address = address(ctx.topic)
      assert String.starts_with?(topic_address, "#{ctx.topic.character.username}@")
      refute topic_address == group_address

      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.topic))
      # the positive first: the group's address, with its copy entries, in the hero
      |> shows_address(@hero, group_address)
      |> assert_has(copy_entry(@hero, "!", group_address))
      |> assert_has(copy_entry(@hero, "@", group_address))
      |> shows_address(@topic_info, topic_address)
      |> assert_has(copy_entry(@topic_info, "!", topic_address))
      |> assert_has(copy_entry(@topic_info, "@", topic_address))
      |> refute_has("#{@topic_info} [data-role=group-address]", text: "+")
      # each address has copy entries of its own (ids from the prefix), and the hero has no copy of the topic's
      |> assert_has("#group-hero-address-#{id(ctx.group)}-lemmy")
      |> assert_has("#group-topic-address-#{id(ctx.topic)}-lemmy")
      |> refute_has("#{@hero} [data-clipboard-text$='#{topic_address}']")
      |> refute_has("#{@topic_info} [data-clipboard-text$='#{group_address}']")
    end

    # old test, when the address was one copy target with its `+` prefix
    # test "the hero keeps the group's address, and the topic's is under the tabs", ctx do
    #   group_address = Bonfire.Me.Characters.display_username(ctx.group, true)
    #   topic_address = Bonfire.Me.Characters.display_username(ctx.topic, true)
    #   assert String.starts_with?(topic_address, "+#{ctx.topic.character.username}@")
    #   as_creator(ctx)
    #   |> visit(topic_path(ctx.group, ctx.topic))
    #   |> assert_has("#{@hero} [data-role=group-address][phx-hook=Copy][data-clipboard-text='#{group_address}']")
    #   |> assert_has("#{@topic_info} [data-role=group-address][phx-hook=Copy][data-clipboard-text='#{topic_address}']")
    #   |> assert_has("#group-hero-address-#{id(ctx.group)}")
    #   |> assert_has("#group-topic-address-#{id(ctx.topic)}")
    # end

    test "the block is under the topic tabs, and the group page has none", ctx do
      {:ok, view, html} = live(as_creator(ctx), topic_path(ctx.group, ctx.topic))

      # the tabs come before the topic's block in the page
      [before_info, _info] = String.split(html, "data-role=\"group-topic-info\"", parts: 2)
      assert before_info =~ "data-id=\"group_topics\""

      view
      |> element("#group-topic-all")
      |> render_click()

      assert_patch(view)
      assert has_element?(view, "#{@hero} [data-role=group-address]")
      refute has_element?(view, @topic_info)
    end

    test "a topic with a description shows it under the tabs; one without shows none", ctx do
      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.topic))
      |> assert_has("#{@topic_info} [data-role=group-topic-summary]",
        text: "Passages worth discussing."
      )

      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.sibling))
      |> assert_has(@topic_info)
      |> refute_has("[data-role=group-topic-summary]")
    end

    test "a standalone topic shows its address in its header", ctx do
      standalone =
        Simulate.fake_category!(ctx.creator, nil, %{name: "Standalone topic", type: :topic})

      topic_address = address(standalone)
      assert String.starts_with?(topic_address, standalone.character.username)

      as_creator(ctx)
      |> visit("/+#{standalone.character.username}")
      |> assert_has("[data-id=topic_subheader]", text: "Standalone topic")
      |> shows_address("[data-id=topic_subheader]", topic_address)
      |> assert_has(copy_entry("[data-id=topic_subheader]", "!", topic_address))
      |> assert_has(copy_entry("[data-id=topic_subheader]", "@", topic_address))
      # old: the `+` prefixed address was the copy target
      # |> assert_has("[data-id=topic_subheader] [data-role=group-address][phx-hook=Copy][data-clipboard-text='#{topic_address}']")
      |> refute_has(@topic_info)
    end
  end

  describe "switching" do
    test "a topic chip patches to the topic's in-group URL, keeping the page", ctx do
      {:ok, view, _html} = live(as_creator(ctx), group_path(ctx.group))

      view
      |> element("#group-topic-link-#{id(ctx.topic)}")
      |> render_click()

      assert assert_patch(view) =~ topic_path(ctx.group, ctx.topic)
      assert has_element?(view, "#{@current_chip}[aria-current=page]", "Reading notes")
      assert has_element?(view, "[data-id=group_hero]")
    end

    # the tests above only check the URL and the chip; this one checks the feed under them follows
    test "a topic chip filters the feed to that topic's posts", ctx do
      Simulate.fake_post_in_topic!(ctx.creator, ctx.topic, "<p>topic entry</p>")
      Simulate.fake_post_in_topic!(ctx.creator, ctx.sibling, "<p>sibling entry</p>")
      Simulate.fake_post_in_group!(ctx.creator, ctx.group, "<p>group entry</p>")

      as_creator(ctx)
      |> visit(group_path(ctx.group))
      |> wait_async()
      |> assert_has("[data-id=feed]", text: "sibling entry")
      |> click_link("#group-topic-link-#{id(ctx.topic)}", "Reading notes")
      |> wait_async()
      |> assert_has("[data-id=feed]", text: "topic entry")
      |> refute_has("[data-id=feed]", text: "sibling entry")
      |> refute_has("[data-id=feed]", text: "group entry")
    end

    test "opening a topic's in-group URL shows only that topic's posts", ctx do
      Simulate.fake_post_in_topic!(ctx.creator, ctx.topic, "<p>topic entry</p>")
      Simulate.fake_post_in_topic!(ctx.creator, ctx.sibling, "<p>sibling entry</p>")

      as_creator(ctx)
      |> visit(topic_path(ctx.group, ctx.topic))
      |> wait_async()
      |> assert_has("[data-id=feed]", text: "topic entry")
      |> refute_has("[data-id=feed]", text: "sibling entry")
    end

    test "a sibling's chip patches from one topic to the other", ctx do
      {:ok, view, _html} = live(as_creator(ctx), topic_path(ctx.group, ctx.topic))

      view
      |> element("#group-topic-link-#{id(ctx.sibling)}")
      |> render_click()

      assert assert_patch(view) =~ topic_path(ctx.group, ctx.sibling)
      assert has_element?(view, "#{@current_chip}[aria-current=page]", "Book club")
    end

    test "All patches back to the group", ctx do
      {:ok, view, _html} = live(as_creator(ctx), topic_path(ctx.group, ctx.topic))

      view
      |> element("#group-topic-all")
      |> render_click()

      assert assert_patch(view) =~ group_path(ctx.group)
      assert has_element?(view, "#group-topic-all[aria-current=page]")
      refute has_element?(view, "[data-id=topic_subheader]")
    end

    # a patch can name a topic this viewer can't load: a stale link, Back to a topic since removed or renamed
    test "patching to a topic that can't be loaded keeps the group page", ctx do
      {:ok, view, _html} = live(as_creator(ctx), group_path(ctx.group))

      render_patch(view, group_path(ctx.group) <> "/topic/no_such_topic")

      assert Process.alive?(view.pid)
      # the test's own patch first, then the page's patch back
      assert_patch(view, group_path(ctx.group) <> "/topic/no_such_topic")
      assert URI.parse(assert_patch(view)).path == group_path(ctx.group)
      assert render(view) =~ "That topic isn&#39;t available."
      assert has_element?(view, "[data-id=group_hero] h1", "Reading together")
      assert has_element?(view, "#group-topic-all[aria-current=page]")
    end
  end

  describe "one page per topic" do
    test "/+topic for a topic in a group redirects to the in-group URL", ctx do
      as_creator(ctx)
      |> visit("/+#{ctx.topic.character.username}")
      |> assert_path(topic_path(ctx.group, ctx.topic))
    end

    # the remote-follow flow and the tab routes have no in-group equivalent, so they stay on the topic's own page
    test "/+topic/interact/follow is not redirected", ctx do
      path = "/+#{ctx.topic.character.username}/interact/follow"

      as_creator(ctx)
      |> visit(path)
      |> assert_path(path)
    end

    test "/topic/<id>/<tab> is not redirected", ctx do
      path = "/topic/#{id(ctx.topic)}/followers"

      as_creator(ctx)
      |> visit(path)
      |> assert_path(path)
    end

    test "a top-level topic keeps the full topic header", ctx do
      standalone = Simulate.fake_category!(ctx.creator, nil, %{name: "Standalone topic"})

      as_creator(ctx)
      |> visit("/+#{standalone.character.username}")
      |> assert_has("[data-id=topic_subheader]", text: "Standalone topic")
      |> refute_has("[data-id=topic_subheader][data-variant=compact]")
      |> refute_has("[data-id=group_hero]")
    end
  end
end
