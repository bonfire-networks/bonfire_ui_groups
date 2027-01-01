defmodule Bonfire.UI.Groups.GroupSettingsInvitesTest do
  @moduledoc "A group's invite links, in its settings: whoever may invite to the group makes, sees and revokes them there. The instance's own invites are not shown."
  use Bonfire.UI.Groups.ConnCase, async: false
  use Repatch.ExUnit
  @moduletag :ui

  alias Bonfire.Classify.Categories
  alias Bonfire.Classify.Simulate
  alias Bonfire.Invite.Links

  setup do
    Process.put(:federating, false)

    account = fake_account!()
    owner = fake_user!(account)

    group =
      Simulate.fake_group!(owner, %{
        name: "Garden circle",
        membership: "invite_only",
        visibility: "members:private",
        participation: "group_members",
        default_content_visibility: "members:private"
      })

    {:ok,
     owner: owner,
     group: group,
     path: "/&#{group.character.username}/settings/invites",
     as_owner: conn(user: owner, account: account)}
  end

  defp link!(maker, opts \\ []) do
    assert {:ok, link} = Links.create(maker, %{"max_uses" => 5, "max_days_valid" => 2}, opts)
    link
  end

  test "someone who may invite to the group, but not to the instance, makes a link that lets people in",
       %{owner: owner, group: group, path: path, as_owner: conn} do
    refute Bonfire.Boundaries.can?(owner, :invite, :instance) == true

    session =
      conn
      |> visit(String.trim_trailing(path, "/invites"))
      |> click_link("#group_settings_invites_link", "Invite links")
      |> click_button("Generate a new invite link")
      |> assert_has("#invites_list tr", count: 1)

    assert %{edges: [link]} = Links.list_paginated([], current_user: owner, object: group)
    assert_has(session, "#invites_list input[value$='/invitation/#{link.id}']")

    person = fake_user!()
    assert {:ok, _} = Links.use_link(person, link.id)
    assert Categories.member?(person, group)
  end

  test "a link's QR code has the group's icon in the middle, not the one for invites to the instance",
       %{
         owner: owner,
         group: group,
         path: path,
         as_owner: conn
       } do
    link = link!(owner, object: group)

    image =
      Bonfire.UI.Common.QRCodeController.path(Links.link_url(link), "ph:users-three-fill")

    conn
    |> visit(path)
    |> click_button("#invites_list [data-role=qr_link]", "Invite with QR code")
    |> assert_has("[data-role=qr_code] img[src='#{image}']")
  end

  test "it lists who was invited by name and hasn't joined yet", %{
    owner: owner,
    group: group,
    path: path,
    as_owner: conn
  } do
    [waiting, joined] = for _ <- 1..2, do: fake_user!()
    conn |> visit(path) |> refute_has("[data-role=invited_people]")

    for person <- [waiting, joined],
        do: assert({:ok, _} = Categories.invite(owner, person, group, []))

    conn
    |> visit(path)
    |> assert_has("[data-role=invited_people]", text: waiting.profile.name)
    |> assert_has("[data-role=invited_people]", text: joined.profile.name)

    assert {:ok, %{member: true}} = Categories.join_and_follow_group(joined, id(group))

    conn
    |> visit(path)
    |> assert_has("[data-role=invited_people]", text: waiting.profile.name)
    |> refute_has("[data-role=invited_people]", text: joined.profile.name)
  end

  test "it shows this group's links, not another group's or the instance's", %{
    owner: owner,
    group: group,
    path: path,
    as_owner: conn
  } do
    link = link!(owner, object: group)
    other = link!(owner, object: Simulate.fake_group!(owner, %{name: "Other group"}))
    instance = link!(nil, skip_boundary_check: true)

    conn
    |> visit(path)
    |> assert_has("#invites_list tr", count: 1)
    |> assert_has("#invite_#{link.id}")
    |> refute_has("#invite_#{other.id}")
    |> refute_has("#invite_#{instance.id}")
  end

  test "the instance's list doesn't show a group's links", %{owner: owner, group: group} do
    account = fake_account!()
    admin = fake_admin!(account)
    link = link!(owner, object: group)
    instance = link!(admin)

    conn(user: admin, account: account)
    |> visit("/settings/instance/invites")
    |> assert_has("#invite_#{instance.id}")
    |> refute_has("#invite_#{link.id}")
  end

  test "another moderator revokes a link, and it stops working", %{
    owner: owner,
    group: group,
    path: path
  } do
    account = fake_account!()
    moderator = fake_user!(account)
    assert {:ok, _} = Categories.join_group(moderator, group, skip_boundary_check: true)
    assert {:ok, _} = Categories.add_moderator(owner, group, moderator)

    link = link!(owner, object: group)
    assert Links.redeemable?(link.id), "control: it works"

    conn(user: moderator, account: account)
    |> visit(path)
    |> click_button("[data-role=delete_invite]", "Delete")
    |> refute_has("#invite_#{link.id}")

    refute Links.redeemable?(link.id)
  end

  test "a member who may not invite sees no links and can't make or revoke one", %{
    owner: owner,
    group: group,
    path: path
  } do
    account = fake_account!()
    member = fake_user!(account)
    link = link!(owner, object: group)
    assert {:ok, _} = Links.use_link(member, link.id)

    conn(user: member, account: account)
    |> visit(path)
    |> refute_has("#invites_list")
    |> refute_has("[data-id=generate_invite_link]")

    assert {:error, :not_permitted} = Links.create(member, %{}, object: group)
    assert {:error, :not_permitted} = Links.delete(link.id, current_user: member)

    assert {:error, :not_permitted} =
             Links.list_paginated([], current_user: member, object: group)

    assert Links.redeemable?(link.id)
  end

  test "a new link lasts a week with no limit on uses, unless they choose otherwise", %{
    owner: owner,
    group: group,
    path: path,
    as_owner: conn
  } do
    conn |> visit(path) |> click_button("Generate a new invite link")

    assert %{edges: [%{max_uses: nil, max_days_valid: 7}]} =
             Links.list_paginated([], current_user: owner, object: group)
  end

  describe "also inviting people to the instance" do
    # shared, as the page is connected in another process than the test's
    defp invite_only_instance! do
      Repatch.patch(Bonfire.Me.Accounts, :instance_is_invite_only?, [mode: :shared], fn ->
        true
      end)
    end

    test "is offered on an invite-only instance, to someone who may invite to both", %{} do
      account = fake_account!()
      admin = fake_admin!(account)
      group = Simulate.fake_group!(admin, %{name: "Admins' group", membership: "invite_only"})
      path = "/&#{group.character.username}/settings/invites"

      conn = conn(user: admin, account: account)

      conn
      |> visit(path)
      |> assert_has("[data-id=generate_invite_link]")
      |> refute_has("[data-role=with_signup]")

      # control: the same person is offered it once signups need an invite
      invite_only_instance!()

      conn
      |> visit(path)
      |> check("Also allow them to sign up to this instance")
      |> click_button("Generate a new invite link")
      |> assert_has("#invites_list tr", count: 1)

      assert %{edges: [%{with_signup: true}]} =
               Links.list_paginated([], current_user: admin, object: group)
    end

    test "isn't offered to someone who may not invite to the instance, nor where signups are open",
         %{path: path, as_owner: conn} do
      conn
      |> visit(path)
      |> assert_has("[data-id=generate_invite_link]")
      |> refute_has("[data-role=with_signup]")

      invite_only_instance!()

      conn
      |> visit(path)
      |> assert_has("[data-id=generate_invite_link]")
      |> refute_has("[data-role=with_signup]")
    end
  end
end
