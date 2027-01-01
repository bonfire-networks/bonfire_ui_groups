if Bonfire.Common.Extend.extension_enabled?(:bonfire_invite_links) do
  defmodule Bonfire.UI.Groups.GroupInvitePeopleTest do
    @moduledoc "The Invite button in a group's People settings: a moderator invites people by name, who are told in their notifications and join from the group's page."
    use Bonfire.UI.Groups.ConnCase, async: false
    @moduletag :ui

    import Phoenix.LiveViewTest,
      only: [
        element: 2,
        element: 3,
        has_element?: 2,
        has_element?: 3,
        render: 1,
        render_click: 1,
        render_click: 3
      ]

    alias Bonfire.Classify.Categories
    alias Bonfire.Classify.Simulate

    @invite_button "#group-settings-people [data-role=invite_people] button"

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
       path: "/&#{group.character.username}",
       as_owner: conn(user: owner, account: account)}
    end

    defp pick_and_send(view, people) do
      view |> element(@invite_button) |> render_click()

      for person <- people do
        view
        |> Phoenix.LiveViewTest.with_target("[data-role=invite_picker]")
        |> render_click("toggle", %{
          "id" => id(person),
          "name" => person.profile.name,
          "type" => "user"
        })
      end

      view |> element("[data-role=contact_picker_submit]") |> render_click()
    end

    test "a moderator who doesn't moderate the instance invites someone, who is told, and is a member once they press Join",
         %{owner: owner, group: group, path: path, as_owner: conn} do
      refute Bonfire.Boundaries.can?(owner, :mediate, :instance) == true

      account = fake_account!()
      person = fake_user!(account)

      {:ok, view, _html} = Phoenix.LiveViewTest.live(conn, path <> "/settings")
      pick_and_send(view, [person])
      assert render(view) =~ "1 person invited"

      refute Categories.member?(person, group)

      as_person = conn(user: person, account: account)

      as_person
      |> visit("/notifications")
      |> wait_async()
      |> assert_has("[data-id=feed] article", text: owner.profile.name)
      |> assert_has("[data-id=feed] article", text: "invited you to")
      |> assert_has("[data-id=feed] article", text: "Garden circle")

      as_person
      |> visit(path)
      |> click_button("[data-role=group-hero-actions] button", "Join")

      assert Categories.member?(person, group)
    end

    test "someone who wasn't invited isn't offered Join on an invite-only group", %{path: path} do
      account = fake_account!()

      conn(user: fake_user!(account), account: account)
      |> visit(path)
      |> refute_has("[data-role=group-hero-actions] button", text: "Join")
    end

    test "the group's invite links are below the people", %{as_owner: conn, path: path} do
      {:ok, view, _html} = Phoenix.LiveViewTest.live(conn, path <> "/settings")
      view |> element(@invite_button) |> render_click()

      assert has_element?(view, "[data-role=invite_picker] form[data-id=generate_invite_link]")
    end

    test "says who could not be invited, and still invites the others", %{
      owner: owner,
      group: group,
      as_owner: conn,
      path: path
    } do
      member = fake_user!(fake_account!())
      assert {:ok, _} = Categories.add_member(owner, group, id(member), skip_boundary_check: true)
      person = fake_user!(fake_account!())

      {:ok, view, _html} = Phoenix.LiveViewTest.live(conn, path <> "/settings")
      pick_and_send(view, [member, person])

      html = render(view)
      assert html =~ "1 person invited"
      assert html =~ "already a member"
      assert Bonfire.Boundaries.can?(person, :join, group) == true
    end

    @menu_invite "[data-role=group-hero-more] [data-role=group-hero-invite]"

    test "the group's ⋯ menu has Invite for a moderator, which opens the same window", %{
      group: group,
      as_owner: conn,
      path: path
    } do
      person = fake_user!(fake_account!())

      {:ok, view, _html} = Phoenix.LiveViewTest.live(conn, path)
      view |> element("#{@menu_invite} button", "Invite") |> render_click()
      assert has_element?(view, "[data-role=invite_picker] form[data-id=generate_invite_link]")

      view
      |> Phoenix.LiveViewTest.with_target("[data-role=invite_picker]")
      |> render_click("toggle", %{
        "id" => id(person),
        "name" => person.profile.name,
        "type" => "user"
      })

      view |> element("[data-role=contact_picker_submit]") |> render_click()
      assert render(view) =~ "1 person invited"
      assert Bonfire.Boundaries.can?(person, :join, group) == true
    end

    test "the ⋯ menu has no Invite for an ordinary member, until they are allowed to invite", %{
      owner: owner,
      group: group,
      path: path
    } do
      account = fake_account!()
      member = fake_user!(account)
      assert {:ok, _} = Categories.add_member(owner, group, id(member), skip_boundary_check: true)
      as_member = conn(user: member, account: account)

      as_member
      |> visit(path)
      |> assert_has("[data-role=group-hero-more]")
      |> refute_has(@menu_invite)

      # by permission, not by being a moderator
      assert {:ok, _} =
               Bonfire.Boundaries.Controlleds.grant_verbs(member, group, [:invite],
                 current_user: owner
               )

      as_member
      |> visit(path)
      |> refute_has("[data-role=group-hero-actions] a", text: "Manage")
      |> assert_has("#{@menu_invite} button", text: "Invite")
    end

    defp pick_circle_and_send(view, circle) do
      view |> element(@invite_button) |> render_click()

      view
      |> Phoenix.LiveViewTest.with_target("[data-role=invite_picker]")
      |> render_click("toggle", %{"id" => id(circle), "name" => "regulars", "type" => "circle"})

      view |> element("[data-role=contact_picker_submit]") |> render_click()
      render(view)
    end

    test "inviting a circle passes over those who are members already, and says how many were invited",
         %{
           owner: owner,
           group: group,
           as_owner: conn,
           path: path
         } do
      {:ok, circle} = Bonfire.Boundaries.Circles.create(owner, %{named: %{name: "regulars"}})
      [member | people] = for _ <- 1..3, do: fake_user!(fake_account!())
      assert {:ok, _} = Categories.add_member(owner, group, id(member), skip_boundary_check: true)

      for person <- [member | people],
          do: Bonfire.Boundaries.Circles.add_to_circles(person, circle, current_user: owner)

      {:ok, view, _html} = Phoenix.LiveViewTest.live(conn, path <> "/settings")
      html = pick_circle_and_send(view, circle)

      assert html =~ "2 people invited"
      refute html =~ "already a member"
      refute html =~ "Could not invite"
      for person <- people, do: assert(Bonfire.Boundaries.can?(person, :join, group) == true)
    end

    test "inviting a circle whose people are all members says there was nobody new, not to pick someone",
         %{
           owner: owner,
           group: group,
           as_owner: conn,
           path: path
         } do
      {:ok, circle} = Bonfire.Boundaries.Circles.create(owner, %{named: %{name: "regulars"}})
      member = fake_user!(fake_account!())
      assert {:ok, _} = Categories.add_member(owner, group, id(member), skip_boundary_check: true)
      Bonfire.Boundaries.Circles.add_to_circles(member, circle, current_user: owner)

      {:ok, view, _html} = Phoenix.LiveViewTest.live(conn, path <> "/settings")
      html = pick_circle_and_send(view, circle)

      assert html =~ "nobody new to invite"
      refute html =~ "already a member"
      refute html =~ "Pick who to invite"
    end

    test "an ordinary member has no Invite button, and the old Add member search is gone for a moderator",
         %{owner: owner, group: group, as_owner: conn, path: path} do
      account = fake_account!()
      member = fake_user!(account)
      assert {:ok, _} = Categories.add_member(owner, group, id(member), skip_boundary_check: true)

      conn(user: member, account: account)
      |> visit(path <> "/settings")
      |> refute_has("[data-role=invite_people]")

      # even one who moderates the instance too, who used to get it
      Bonfire.Me.Fake.instance_moderator!(owner)
      {:ok, view, _html} = Phoenix.LiveViewTest.live(conn, path <> "/settings")
      assert has_element?(view, @invite_button, "Invite")
      refute has_element?(view, "#add_member_form")
    end
  end
end
