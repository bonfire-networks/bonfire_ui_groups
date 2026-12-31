defmodule Bonfire.UI.Groups.GroupHeroTest do
  @moduledoc """
  The group header (`Bonfire.UI.Groups.GroupHeroLive`): the same header for everyone, where only the actions differ. Visitors get Join and follow; members get their membership as a status, the bell, and Leave in the ⋯ menu. Which actions show depends on the viewer's membership, not on `view_mode`: a non-member of an open public group can read everything (`:full`) and still needs Join.
  """
  use Bonfire.UI.Groups.ConnCase, async: System.get_env("TEST_UI_ASYNC") != "no"
  @moduletag :ui

  doctest Bonfire.UI.Groups.GroupHeroLive
  doctest Bonfire.UI.Groups.GroupHeroActionsLive

  alias Bonfire.Classify.Simulate
  alias Bonfire.Classify.Categories

  @hero "[data-id=group_hero]"
  @visitor "[data-id=group_hero][data-variant=visitor]"
  @member "[data-id=group_hero][data-variant=member]"

  setup do
    creator_account = fake_account!()
    creator = fake_user!(creator_account)

    group =
      Simulate.fake_group!(creator, %{
        name: "Reading together",
        membership: "open",
        visibility: "global",
        participation: "group_members",
        default_content_visibility: "public"
      })

    %{creator: creator, creator_account: creator_account, group: group}
  end

  defp group_path(group), do: "/group/#{group.character.username}"

  defp signed_in do
    account = fake_account!()
    user = fake_user!(account)
    {user, conn(user: user, account: account)}
  end

  describe "visitors" do
    test "a guest is offered Join and follow in the header", %{group: group} do
      # a guest has no LiveView socket, so the page they get is the static render, which `visit` does not give (it connects a LiveView)
      # conn()
      # |> visit(group_path(group))
      conn()
      |> get_conn_render(group_path(group))
      |> assert_has(@visitor)
      |> assert_has("#{@hero} h1", text: "Reading together")
      |> assert_has("#{@hero} [data-role=group-hero-members]", text: "1 member")
      |> assert_has("#{@hero} [data-role=group-hero-actions]", text: "Join")
      |> assert_has(
        "#{@hero} [data-role=group-hero-actions] [aria-label='Follow without joining']"
      )
      |> refute_has(@member)
    end

    # `view_mode` is `:full` here, so it can't be what picks the header
    test "a signed-in non-member of an open public group is offered Join", %{group: group} do
      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> assert_has(@visitor)
      |> refute_has(@member)
    end

    test "the group's name comes before the actions in the page, so it is read first", %{
      group: group
    } do
      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} [data-role=group-hero-text] h1", text: "Reading together")
      |> assert_has("#{@hero} [data-role=group-hero-text] ~ [data-role=group-hero-actions]")
    end

    test "the username is shown without the instance when the instance does not federate", %{
      group: group
    } do
      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} [data-role=group-address]")

      Process.put(:federating, false)

      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} [data-role=group-username]",
        text: group.character.username,
        exact: true
      )
      |> refute_has("#{@hero} [data-role=group-address]")

      # manual mode still federates
      Process.put(:federating, :manual)

      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} [data-role=group-address]")
    end

    test "a username that repeats the name is hidden when the instance does not federate, and stays in the address when it does",
         %{creator: creator} do
      group = Simulate.fake_group!(creator, %{name: "Memes", visibility: "global"})
      {:ok, group} = Categories.get(id(group), [:default, skip_boundary_check: true])
      name = group.character.username

      {:ok, _} = Categories.update(creator, group, %{profile: %{name: name}})

      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} [data-role=group-address]")

      Process.put(:federating, false)

      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} h1", text: name)
      |> refute_has("#{@hero} [data-role=group-username]")
    end

    test "the address is shown in full, with no prefix, and copies in three forms", %{
      group: group
    } do
      address = Bonfire.Me.Characters.display_username(group, true, nil, "")
      [handle, host] = String.split(address, "@", parts: 2)
      # the same value the ⋯ menu's Copy link copies
      link = Bonfire.Common.URIs.canonical_url(group, preload_if_needed: true)
      entry = "#{@hero} [data-role=group-address-copy][phx-hook=Copy]"

      # the visible text may break before the host (`<wbr>`), so the handle and the host are checked apart
      # a guest has no LiveView socket, so the page they get is the static render, which `visit` does not give (it connects a LiveView)
      # conn()
      # |> visit(group_path(group))
      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} [data-role=group-address]", text: handle)
      |> assert_has("#{@hero} [data-role=group-address]", text: "@#{host}")
      |> refute_has("#{@hero} [data-role=group-address]", text: "&")
      |> assert_has("#{entry}[data-clipboard-text='!#{address}']")
      |> assert_has("#{entry}[data-clipboard-text='@#{address}']")
      |> assert_has("#{entry}[data-clipboard-text='#{link}']")
      # a guest gets `name@host` as the first row, and the rows show the values they copy
      |> assert_has("#{entry}[data-form=plain][data-clipboard-text='#{address}']", text: address)
      |> assert_has("#{entry}[data-form=bang]", text: "!#{address}")
      |> assert_has("#{entry}[data-form=at]", text: "@#{address}")
      # the link row keeps its label: the URL is only in its `title` and what it copies
      |> assert_has("#{entry}[data-form=link][title='#{link}']", text: "Link")
      |> assert_has("#{@hero} li:nth-child(2) [data-form=plain]")
      |> assert_has("#{@hero} [data-role=group-address-heading]", text: "Copy address as")
      # each row has the copy icon, and the check icon (hidden) that the Copy hook shows for a moment after a copy
      |> then(fn session ->
        Enum.reduce(~w(plain bang at link), session, fn form, session ->
          session
          |> assert_has("#{entry}[data-form=#{form}] [data-role=copy-icon]")
          |> assert_has("#{entry}[data-form=#{form}] [data-role=copied-icon].hidden")
        end)
      end)
    end

    test "picking a form copies it, saves it as the user's choice, and shows the address in it everywhere",
         %{group: group, creator: creator} do
      other = Simulate.fake_group!(creator, %{name: "Other place", visibility: "global"})
      address = Bonfire.Me.Characters.display_username(group, true, nil, "")
      other_address = Bonfire.Me.Characters.display_username(other, true, nil, "")
      [handle, _host] = String.split(address, "@", parts: 2)
      [other_handle, other_host] = String.split(other_address, "@", parts: 2)
      {user, conn} = signed_in()
      entry = "#{@hero} [data-role=group-address-copy]"
      trigger = "#{@hero} button[phx-hook=Copy][data-role=group-address-trigger]"

      # the positive first: before any choice the plain form shows, with the plain row first
      conn
      |> visit(group_path(group))
      |> wait_async()
      |> assert_has("#{trigger}[data-clipboard-text='#{address}']")
      # the visible text breaks before the host (`<wbr>`), so the handle and the host are checked apart
      |> assert_has("#{@hero} [data-role=group-address]", text: handle)
      |> refute_has("#{@hero} [data-role=group-address]", text: "!#{handle}")
      |> assert_has("#{@hero} li:nth-child(2) [data-form=plain]")
      |> click_button("#{entry}[data-form=bang]", "!#{address}")
      # without a new visit: the pick is at once the address shown, and what the trigger copies
      |> assert_has("#{@hero} [data-role=group-address]", text: "!#{handle}")
      |> assert_has("#{trigger}[data-clipboard-text='!#{address}']")
      # the trigger swaps its icon after a copy (client-side), as the rows do
      |> assert_has("#{trigger} [data-role=copy-icon]")
      |> assert_has("#{trigger} [data-role=copied-icon].hidden")

      # the choice is stored on the user
      saved_user = Bonfire.Me.Users.get_current(user.id)

      # `Settings.put` stores a string as an atom
      assert "bang" ==
               [:ui, :group_address_form]
               |> Bonfire.Common.Settings.get(nil, current_user: saved_user)
               |> to_string()

      # another group, and a fresh page load: the address shows with `!`, and that row is first
      conn
      |> visit(group_path(other))
      |> assert_has("#{@hero} [data-role=group-address]", text: "!#{other_handle}")
      |> assert_has("#{@hero} [data-role=group-address]", text: "@#{other_host}")
      |> assert_has("#{@hero} li:nth-child(2) [data-form=bang]")
      |> assert_has("#{entry}[data-form=plain][data-clipboard-text='#{other_address}']")
    end

    # old test, when the address was one copy target with the `&` prefix
    # test "the address is shown in full and copyable", %{group: group} do
    #   address = Bonfire.Me.Characters.display_username(group, true)
    #   [handle, host] = String.split(address, "@", parts: 2)
    #   conn()
    #   |> get_conn_render(group_path(group))
    #   |> assert_has(
    #     "#{@hero} [data-role=group-address][phx-hook=Copy][data-clipboard-text='#{address}']",
    #     text: handle
    #   )
    #   |> assert_has("#{@hero} [data-role=group-address]", text: "@#{host}")
    # end

    test "Copy link copies the group's ActivityPub id", %{group: group} do
      ap_id = Bonfire.Common.URIs.canonical_url(group, preload_if_needed: true)
      # the positive first: a local group's id is its actor URL here, not its page
      assert ap_id =~ Bonfire.Common.URIs.base_url() <> "/pub/"
      # the ⋯ menu is for someone signed in
      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> assert_has("#{@hero} #group-hero-copy-url-#{group.id}[href='#{ap_id}']")
    end

    test "Copy link on a group mirrored from elsewhere copies its id there", %{creator: creator} do
      mirrored = Simulate.fake_group!(creator, %{name: "Mirrored", visibility: "global"})

      assert {:ok, _} =
               Bonfire.Federate.ActivityPub.Peered.save_canonical_uri(
                 mirrored,
                 "https://elsewhere.local/c/mirrored"
               )

      {_user, conn} = signed_in()

      conn
      |> visit("/group/#{mirrored.id}")
      |> assert_has(
        "#{@hero} #group-hero-copy-url-#{mirrored.id}[href='https://elsewhere.local/c/mirrored']"
      )
    end

    # a mirror's count is the people we know of in it (those of ours who joined, and whom its origin names), not its origin's; the local group's stays "1 member" (the first test)
    test "a group mirrored from elsewhere counts the members known here", %{creator: creator} do
      # open and global, so anyone may see who is in it
      mirrored =
        Simulate.fake_group!(creator, %{
          name: "Mirrored",
          membership: "open",
          visibility: "global"
        })

      assert {:ok, _} =
               Bonfire.Federate.ActivityPub.Peered.save_canonical_uri(
                 mirrored,
                 "https://elsewhere.local/c/mirrored"
               )

      {_user, conn} = signed_in()

      conn
      |> visit("/group/#{mirrored.id}")
      |> assert_has("#{@hero} [data-role=group-hero-members]", text: "1 known member")
      |> visit("/group/#{mirrored.id}/about")
      |> wait_async()
      |> assert_has("div.text-sm", text: "Known members")
    end

    # a group hosted here answers to its instance's admins and rules; a mirror's admins and rules are elsewhere
    test "the moderators lists name the instance's authority over a group hosted here, and not over a mirror",
         %{creator: creator, creator_account: creator_account, group: group} do
      conn = conn(user: creator, account: creator_account)
      username = group.character.username

      conn
      |> visit("/group/#{username}/members")
      |> wait_async()
      |> click_button("Moderators")
      |> assert_has("[data-role=group-instance-authority]",
        text: "The instance's admins can also manage it, and the instance's rules apply here too."
      )
      |> assert_has("[data-role=group-instance-authority] a", text: "Read the instance's rules")
      |> visit("/&#{username}/settings/moderators")
      |> wait_async()
      |> assert_has("#group-moderators")
      |> assert_has("[data-role=group-instance-authority]",
        text: "The instance's admins can also manage it, and the instance's rules apply here too."
      )
      |> assert_has("[data-role=group-instance-authority] a", text: "Read the instance's rules")
      |> visit("/group/#{username}/about")
      |> wait_async()
      |> assert_has("div.type-heading", text: "Members")
      |> refute_has("[data-role=group-instance-authority]")

      mirrored = Simulate.fake_group!(creator, %{name: "Mirrored", visibility: "global"})

      assert {:ok, _} =
               Bonfire.Federate.ActivityPub.Peered.save_canonical_uri(
                 mirrored,
                 "https://elsewhere.local/c/mirrored"
               )

      conn
      |> visit("/group/#{mirrored.id}/members")
      |> wait_async()
      |> click_button("Moderators")
      |> assert_has("#group-member-directory")
      |> refute_has("[data-role=group-instance-authority]")
      |> visit("/&#{mirrored.character.username}/settings/moderators")
      |> wait_async()
      |> refute_has("[data-role=group-instance-authority]")
    end

    # the same tile as the sidebar's, so a group looks the same in both
    test "a group without an avatar shows its initial", %{group: group} do
      # a guest has no LiveView socket, so the page they get is the static render, which `visit` does not give (it connects a LiveView)
      # conn()
      # |> visit(group_path(group))
      conn()
      |> get_conn_render(group_path(group))
      |> assert_has("#{@hero} [data-role=group_tile]", text: "R")
      |> refute_has("#{@hero} [data-role=group_preset_icon]")
    end
  end

  describe "a pending request" do
    setup %{creator: creator} do
      group =
        Simulate.fake_group!(creator, %{
          name: "Ask first",
          membership: "on_request",
          visibility: "global",
          participation: "group_members",
          default_content_visibility: "public"
        })

      %{group: group}
    end

    test "a non-member is offered Request to join", %{group: group} do
      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> assert_has("#{@visitor} [data-role=group-hero-actions]", text: "Request to join")
    end

    test "someone who asked sees Pending, not the member actions", %{group: group} do
      {user, conn} = signed_in()
      assert {:ok, %{requested: true}} = Categories.join_group(user, group)

      conn
      |> visit(group_path(group))
      |> assert_has("#{@visitor} [data-role=group-hero-actions]", text: "Pending")
      |> refute_has(@member)
    end
  end

  describe "members" do
    test "a member sees Joined as a status, and Leave in ⋯", %{group: group} do
      {user, conn} = signed_in()
      {:ok, _} = Categories.join_group(user, group)

      conn
      |> visit(group_path(group))
      |> assert_has(@member)
      |> assert_has("#{@hero} [data-role=group-hero-status]", text: "Joined")
      |> refute_has("#{@hero} [data-role=group-hero-actions]", text: "Joined")
      |> assert_has("#{@hero} [data-role=group-hero-more]", text: "Leave group")
      |> refute_has(@visitor)
    end

    test "the group's moderator sees Moderator as the status, not among the actions, and a settings gear",
         %{
           group: group,
           creator: creator,
           creator_account: account
         } do
      conn(user: creator, account: account)
      |> visit(group_path(group))
      |> assert_has(
        "#{@member} [data-role=group-hero-info] [data-role=group-hero-status]",
        text: "Moderator"
      )
      |> refute_has("#{@hero} [data-role=group-hero-actions]", text: "Moderator")
      |> assert_has("#{@hero} [data-role=group-hero-actions] a[aria-label='Manage']")
      |> refute_has("#{@hero} [data-role=group-hero-more]", text: "Group settings")
    end

    # `{:refresh_membership, id}` re-runs `membership_assigns`, which carries the viewer's membership
    test "joining switches to the member actions without a reload", %{group: group} do
      {_user, conn} = signed_in()

      {:ok, view, _html} = live(conn, group_path(group))
      assert has_element?(view, @visitor)

      view
      |> element("#{@hero} [data-role=group-hero-actions] button", "Join")
      |> render_click()

      assert has_element?(view, @member)
      assert has_element?(view, "#{@hero} [data-role=group-hero-status]", "Joined")
    end

    # a sub-group is its own group (by type, not by having a parent), so the refresh after joining must match the sub-group, not its parent
    test "joining a sub-group switches to the member actions without a reload", %{
      creator: creator,
      group: group
    } do
      subgroup =
        Simulate.fake_category!(creator, group, %{
          name: "Night runs",
          type: :group,
          membership: "open",
          visibility: "global"
        })

      {_user, conn} = signed_in()

      {:ok, view, _html} = live(conn, group_path(subgroup))
      assert has_element?(view, "#{@hero} h1", "Night runs")
      assert has_element?(view, @visitor)

      view
      |> element("#{@hero} [data-role=group-hero-actions] button", "Join")
      |> render_click()

      assert has_element?(view, "#{@hero} [data-role=group-hero-status]", "Joined")
    end

    # the page header is the sticky bar (back, and a guest's sign-in actions), so it stays above the group's own header
    test "the page header stays, for guests and members", %{group: group} do
      {_user, conn} = signed_in()

      for session <- [conn(), conn] do
        session
        |> visit(group_path(group))
        |> assert_has("[data-role=page_header_bar]")
      end
    end

    # the page reads the pin state once, so a toggle has to flip its own label, without a reload
    # joining pins the group to the member's sidebar, so the toggle starts from pinned
    test "unpinning from my sidebar in ⋯ flips the menu's label", %{group: group} do
      {user, conn} = signed_in()
      {:ok, _} = Categories.join_group(user, group)
      assert Bonfire.Social.Pins.pinned?(user, group), "control: joining pinned it"

      conn
      |> visit(group_path(group))
      |> click_button(
        "#{@hero} [data-role=group-hero-more] [data-role=open_modal]",
        "Unpin from sidebar"
      )
      |> click_button("#modal button[phx-value-direction=down]", "Unpin from sidebar")
      |> assert_has("#{@hero} [data-role=group-hero-more]", text: "Pin to sidebar")

      refute Bonfire.Social.Pins.pinned?(user, group)
    end

    test "an admin pinning to everyone's sidebar from ⋯ flips the menu's label", %{group: group} do
      account = fake_account!()
      {:ok, admin} = Bonfire.Me.Users.make_admin(fake_user!(account), skip_boundary_check: true)

      conn(user: admin, account: account)
      |> visit(group_path(group))
      |> click_button("#{@hero} [data-role=instance_pin_toggle]", "Pin to everyone's sidebar")
      |> assert_has("#{@hero} [data-role=instance_pin_toggle]",
        text: "Unpin from everyone's sidebar"
      )
      # an instance-pinned group shows no personal pin row at all
      |> refute_has("#{@hero} [data-role=group-hero-sidebar-pin]")
      |> refute_has("#{@hero} [data-role=group-hero-more]", text: "Pin to sidebar")
      |> refute_has("#{@hero} [data-role=group-hero-more]", text: "Unpin from sidebar")

      assert Bonfire.Social.Pins.pinned?(:instance, group)
    end

    # another admin, another tab or an API client: the page hears of it from `Pins`
    test "⋯ drops the personal pin row when an instance pin is made elsewhere on an open page", %{
      group: group
    } do
      {user, conn} = signed_in()
      {:ok, _} = Categories.join_group(user, group)
      admin = fake_admin!(fake_account!())

      session =
        conn
        |> visit(group_path(group))
        |> assert_has("#{@hero} [data-role=group-hero-sidebar-pin]", text: "Unpin from sidebar")

      {:ok, _} = Bonfire.Social.Pins.pin(admin, group, :instance)

      refute_has(session, "#{@hero} [data-role=group-hero-sidebar-pin]", timeout: 1_000)
    end

    test "the group's settings replace the header", %{
      group: group,
      creator: creator,
      creator_account: account
    } do
      conn(user: creator, account: account)
      |> visit(group_path(group) <> "/settings")
      |> refute_has(@hero)
    end

    # following without joining doesn't make someone a member, so the facepile comes from the members circle, not followers
    test "the facepile shows members, not people who only follow", %{group: group} do
      member_account = fake_account!()
      member = fake_user!(member_account, %{name: "Mara Member"})
      {:ok, _} = Categories.join_group(member, group)

      follower = fake_user!(fake_account!(), %{name: "Felix Follower"})
      {:ok, _} = Bonfire.Social.Graph.Follows.follow(follower, group)

      conn(user: member, account: member_account)
      |> visit(group_path(group))
      |> assert_has("#{@hero} [data-role=group-hero-facepile] [title='Mara Member']")
      |> refute_has("#{@hero} [data-role=group-hero-facepile] [title='Felix Follower']")
      |> assert_has("#{@hero} [data-role=group-hero-members]", text: "2 members")
    end
  end

  # the members pill (faces and total) follows who may see the list of members (`Categories.roster_visible?/2`), as the members tab does: someone who can't sees the moderators and no total
  describe "the members pill" do
    @faces "#{@hero} [data-role=group-hero-facepile]"

    defp group_with_roster(membership) do
      moderator = fake_user!(fake_account!(), %{name: "Mod Erator"})
      member_account = fake_account!()
      member = fake_user!(member_account, %{name: "Mara Member"})

      group =
        Simulate.fake_group!(moderator, %{
          name: "Roster club",
          membership: membership,
          visibility: "global",
          participation: "anyone",
          default_content_visibility: "public"
        })

      {:ok, _} = Categories.add_member(moderator, group, id(member), skip_boundary_check: true)
      assert Categories.member?(member, group), "control: a member"
      {group, member, member_account}
    end

    test "on a group joined by request, a member and a non-member instance admin see the faces and the total" do
      {group, member, member_account} = group_with_roster("on_request")

      admin_account = fake_account!()
      admin = fake_admin!(admin_account)
      refute Categories.member?(admin, group), "control: not a member"

      conn(user: member, account: member_account)
      |> visit(group_path(group))
      |> wait_async()
      |> assert_has("#{@faces} [title='Mara Member']")
      |> assert_has("#{@hero} [data-role=group-hero-members]", text: "2 members")

      conn(user: admin, account: admin_account)
      |> visit(group_path(group))
      |> wait_async()
      |> assert_has("#{@faces} [title='Mara Member']")
      |> assert_has("#{@hero} [data-role=group-hero-members]", text: "2 members")
    end

    test "on a group joined by request, a non-member sees only the moderators' faces and no total" do
      {group, _member, _member_account} = group_with_roster("on_request")
      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> wait_async()
      |> assert_has("#{@faces} [title='Mod Erator']")
      |> refute_has("#{@faces} [title='Mara Member']")
      |> refute_has("#{@hero} [data-role=group-hero-members]")
    end

    test "on a group anyone can join and read, a non-member still sees the members and the total" do
      {group, _member, _member_account} = group_with_roster("open")
      assert Categories.roster_audience(group) == :readers, "control: the list is for readers"
      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> wait_async()
      |> assert_has("#{@faces} [title='Mara Member']")
      |> assert_has("#{@hero} [data-role=group-hero-members]", text: "2 members")
    end
  end

  describe "Share QR code in the ⋯ menu" do
    test "opens a window with the code of the group's link", %{group: group} do
      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> wait_async()
      |> assert_has("#{@hero} a[phx-hook=Copy]", text: "Copy link")
      |> click_button("#{@hero} [data-role=qr_link]", "Share QR code")
      |> assert_has(qr_image(group, "ph:users-three-fill"))
      |> refute_has("[data-role=qr_closed_note]")
    end

    test "has the icon the group picked in the middle of the code", %{
      group: group,
      creator: creator
    } do
      {:ok, _} =
        Bonfire.Classify.Appearance.set_icon(group, "ph:music-notes-fill", current_user: creator)

      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> wait_async()
      |> click_button("#{@hero} [data-role=qr_link]", "Share QR code")
      |> assert_has(qr_image(group, "ph:music-notes-fill"))
    end

    defp qr_image(group, icon) do
      src =
        Bonfire.UI.Common.QRCodeController.path(Bonfire.Common.URIs.canonical_url(group), icon)

      "[data-role=qr_code] img[src='#{src}']"
    end

    test "says that the link only opens the page, for a group that can't be freely joined", %{
      creator: creator
    } do
      group =
        Simulate.fake_group!(creator, %{
          name: "Members only",
          membership: "invite_only",
          visibility: "global"
        })

      {_user, conn} = signed_in()

      conn
      |> visit(group_path(group))
      |> wait_async()
      |> click_button("#{@hero} [data-role=qr_link]", "Share QR code")
      |> assert_has("[data-role=qr_closed_note]", text: "This only opens the page")
    end
  end
end
