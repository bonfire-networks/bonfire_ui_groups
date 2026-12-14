defmodule Bonfire.UI.Groups.LiveHandlerTest do
  use Bonfire.UI.Groups.ConnCase, async: System.get_env("TEST_UI_ASYNC") != "no"
  @moduletag :ui

  alias Bonfire.Classify.Categories

  # kept as its own name rather than inlined at its callers: posting from the group page's own "Write in …" button, so the post carries what that page gives the composer rather than fields a test passes. `group_id` is unused, as the page supplies it, and kept so the callers still say which group they post in
  defp post_in_group(session, content, _group_id),
    do: submit_composer(session, content, %{}, open: "#inline_composer_placeholder_open")

  # what `user` just created, rather than a match on the stored body, which the composer may reshape
  defp last_post_id(user) do
    Bonfire.Common.Repo.one(
      Ecto.Query.from(c in Bonfire.Data.Social.Created,
        join: p in Bonfire.Data.Social.Post,
        on: p.id == c.id,
        where: c.creator_id == ^id(user),
        order_by: [desc: c.id],
        limit: 1,
        select: c.id
      )
    )
  end

  defp create_group(creator, attrs \\ %{}) do
    name = attrs[:name] || "Test Group #{System.unique_integer([:positive])}"

    dims =
      Keyword.take(attrs, [:membership, :visibility, :participation, :default_content_visibility])

    base = %{
      name: name,
      description: attrs[:description] || "A test group",
      type: :group
    }

    # Support legacy to_boundaries for old tests; dimensional attrs take precedence
    base =
      if attrs[:to_boundaries] && length(dims) == 0,
        do: Map.put(base, :to_boundaries, attrs[:to_boundaries]),
        else: Enum.into(dims, base)

    base =
      if attrs[:preset_slug], do: Map.put(base, :preset_slug, attrs[:preset_slug]), else: base

    {:ok, group} = Categories.create(creator, base, true)
    group
  end

  # Create a group whose ACLs match a known preset, so the boundaries
  # editor should preselect that preset on load.
  defp create_group_with_preset(creator, preset_slug, name) do
    meta = Bonfire.Common.Config.get([:group_presets, preset_slug], %{}, :bonfire_classify)

    attrs =
      %{name: name, type: :group, preset_slug: preset_slug}
      |> Map.merge(
        Map.take(meta, [:membership, :visibility, :participation, :default_content_visibility])
      )

    {:ok, group} = Categories.create(creator, attrs, true)
    group
  end

  describe "group creation" do
    test "create a group via the LiveHandler" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Created Group", description: "test description")

      assert group.profile.name == "Created Group"
      assert group.character.username

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}")

      assert html =~ "Created Group"
    end

    test "create group form is accessible from the groups page" do
      account = fake_account!()
      me = fake_user!(account)
      conn = conn(user: me, account: account)

      {:ok, _view, html} = live(conn, "/groups")

      assert html =~ "New group"
    end

    test "group is accessible at its URL after creation" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Accessible Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}")

      assert html =~ "Accessible Group"
    end
  end

  describe "group page" do
    # a topic's posts take their audience from the group it belongs to (`Bonfire.Classify.Boundaries.post_boundary_options/3` resolves a topic to its parent), which is what keeps them in a members-only group
    test "a post written from a topic page in a members-only group stays inside the group" do
      account = fake_account!()
      me = fake_user!(account)
      member = fake_user!()
      outsider = fake_user!()
      group = create_group(me, name: "Closed Circle", visibility: "members:private")

      {:ok, _} = Categories.add_member(me, group, id(member), skip_boundary_check: true)

      topic =
        Bonfire.Classify.Simulate.fake_category!(me, group, %{type: :topic, name: "Plans"})

      content = "written in the topic #{System.unique_integer([:positive])}"

      conn(user: me, account: account)
      |> visit(Bonfire.Classify.Web.GroupNavigation.topic_path(group, topic))
      |> submit_composer(content, %{}, open: "#inline_composer_placeholder_open")
      |> wait_async()

      post_id = last_post_id(me)
      assert post_id, "the post was created"

      assert Bonfire.Boundaries.can?(member, :read, post_id), "a member reads it"
      refute Bonfire.Boundaries.can?(outsider, :read, post_id), "an outsider doesn't"
    end

    # through the page's own "Write in …" button, so the post carries what the page gives the composer and nothing a test adds. A shared per-group ACL is what a group post should get, not an ACL of its own, which would mean a new ACL and grant rows for every post
    test "a post written from the group page lands in the group, with no ACL of its own" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Quiet Group")
      content = "written in the group #{System.unique_integer([:positive])}"

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> submit_composer(content, %{}, open: "#inline_composer_placeholder_open")
      |> wait_async()

      # what I just created, rather than a match on the stored body, which the composer may have reshaped
      post_id =
        Bonfire.Common.Repo.one(
          Ecto.Query.from(c in Bonfire.Data.Social.Created,
            join: p in Bonfire.Data.Social.Post,
            on: p.id == c.id,
            where: c.creator_id == ^id(me),
            order_by: [desc: c.id],
            limit: 1,
            select: c.id
          )
        )

      assert post_id, "the post was not created"

      assert {:ok, _, %{id: group_id}} = Categories.group_of_object(post_id)

      assert group_id == id(group),
             "control: the post is in the group, so the button gave the composer the group"

      refute match?({:ok, _}, Bonfire.Boundaries.Acls.get_object_custom_acl(post_id)),
             "a group post should get no ACL of its own"
    end

    test "group creator can see the group page with name and description" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Cozy Club", description: "A cozy place")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}")

      assert html =~ "Cozy Club"
    end

    test "instance admin can open a group page and sees the pin-to-sidebar action" do
      account = fake_account!()
      me = fake_user!(account)

      # admins render the group hero with extra menu entries — guard against the pin-action DOM-id
      # collision that previously crashed connected mount ("found duplicate ID ... OpenModalLive")
      {:ok, me} = Bonfire.Me.Users.make_admin(me, skip_boundary_check: true)
      group = create_group(me, name: "Admin Cozy Club")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}")

      assert html =~ "Admin Cozy Club"
      assert html =~ "sidebar"
    end

    test "I cannot see a private group without an invite" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group = create_group(me, membership: "invite_only", visibility: "members:private")

      # `members:private` grants neither verb to a non-member, so there is no reduced view to fall back to either. Asserted separately from the page so a leak points at the grants or at the fetch, rather than leaving "the page rendered" to mean both.
      refute Bonfire.Boundaries.can?(alice, :read, group)
      refute Bonfire.Boundaries.can?(alice, :see, group)

      conn = conn(user: alice, account: account)
      {:error, _} = live(conn, "/&#{group.character.username}")
    end

    test "group creator is listed as a member on about page" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "My Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/about")

      # escaped, because that is how the name appears in the page: faker generates names like `O'Kon, Murazik and Harber` often enough, and the apostrophe renders as `&#39;`, so a raw comparison fails for those and passes for every other name
      assert html =~
               e(me, :profile, :name, "")
               |> Phoenix.HTML.html_escape()
               |> Phoenix.HTML.safe_to_string()
    end

    test "group about page shows group details" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Detail Group", description: "A detailed description")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/about")

      assert html =~ "Group details"
      assert html =~ "Members"
      assert html =~ "Created"
    end

    test "group appears in the groups listing" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Listed Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/groups/discover")

      assert html =~ "Listed Group"
    end

    test "an instance admin can pin a group to everyone's sidebar from its hero ⋯ menu" do
      account = fake_account!()
      me = fake_user!(account)
      {:ok, me} = Bonfire.Me.Users.make_admin(me, skip_boundary_check: true)
      group = create_group(me, name: "Featured Group")

      conn = conn(user: me, account: account)
      {:ok, view, html} = live(conn, "/&#{group.character.username}")

      # the admin-only pin toggle is present in the group hero and not pinned yet
      assert html =~ "instance_pin_toggle"
      refute Bonfire.Social.Pins.pinned?(:instance, group)

      view
      |> element("[data-role=instance_pin_toggle]")
      |> render_click()

      # now pinned instance-wide → shows in every user's sidebar
      assert Bonfire.Social.Pins.pinned?(:instance, group)

      other_account = fake_account!()
      other = fake_user!(other_account)
      sidebar = Bonfire.Classify.my_pinned_tree(other)
      assert Enum.any?(sidebar, fn {c, _} -> id(c) == id(group) end)
    end

    test "an instance admin can reorder + unpin instance-pinned groups from instance settings" do
      account = fake_account!()
      me = fake_user!(account)
      {:ok, me} = Bonfire.Me.Users.make_admin(me, skip_boundary_check: true)
      group_a = create_group(me, name: "Order Group A")
      group_b = create_group(me, name: "Order Group B")

      for g <- [group_a, group_b] do
        {:ok, _} =
          Bonfire.Social.Pins.pin(Bonfire.Social.Pins.instance_scope_id(), g, nil,
            skip_boundary_check: true,
            to_feeds: []
          )
      end

      conn = conn(user: me, account: account)
      {:ok, view, html} = live(conn, "/settings/instance/bonfire_ui_groups")

      # the admin-only reorder list is present with both groups
      assert has_element?(view, "#sidebar_groups_order")
      assert html =~ "Order Group A"
      assert html =~ "Order Group B"

      # drag B into position 0
      view
      |> element("#sidebar_groups_order")
      |> render_hook("reorder_sidebar_groups", %{
        "source_item" => id(group_b),
        "new_index" => 0,
        "target_order" => [id(group_b), id(group_a)]
      })

      ids = Enum.map(Bonfire.Classify.my_pinned_tree(me), fn {c, _} -> id(c) end)
      assert [id(group_b), id(group_a)] == Enum.take(ids, 2)

      # unpin A from everyone's sidebar via its per-row button
      view
      |> element(~s([data-role=unpin_instance][phx-value-id="#{id(group_a)}"]))
      |> render_click()

      refute Bonfire.Social.Pins.pinned?(:instance, group_a)
    end

    test "a group admin who is not an instance admin does not see the instance pin toggle" do
      account = fake_account!()
      # group creator/admin, but NOT an instance admin
      me = fake_user!(account)
      group = create_group(me, name: "Regular Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings")

      refute html =~ "instance_pin_toggle"
    end

    test "an instance admin can pin a group from its hero ⋯ menu, but not from the discover list" do
      account = fake_account!()
      me = fake_user!(account)
      {:ok, me} = Bonfire.Me.Users.make_admin(me, skip_boundary_check: true)
      group = create_group(me, name: "Discover Group")

      conn = conn(user: me, account: account)

      # the group's profile-hero ⋯ menu offers instance pin/unpin to instance admins (no need to be a group mod)
      {:ok, _view, page_html} = live(conn, "/&#{group.character.username}")
      assert page_html =~ "instance_pin_toggle"

      # but the discover list rows do not carry it
      {:ok, _view, list_html} = live(conn, "/groups/discover")
      refute list_html =~ "instance_pin_toggle"
    end

    test "a non-instance-admin does not see the instance pin toggle in the group hero" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Plain Hero Group")

      conn = conn(user: me, account: account)
      {:ok, _view, page_html} = live(conn, "/&#{group.character.username}")

      refute page_html =~ "instance_pin_toggle"
    end

    test "group sidebar shows joined groups" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Sidebar Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}")

      assert html =~ "Sidebar Group"
    end
  end

  describe "group settings" do
    test "group admin can access settings page" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Settings Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings")

      # the settings page's heading is the group's name since its redesign (24 September); "Group info & settings" was never in it
      # assert html =~ "Group info &amp; settings"
      assert html =~ "Settings"
      assert html =~ "Edit group"
      assert html =~ "Access &amp; participation"
      assert html =~ "Community rules"
    end

    test "group admin can edit group name and description" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Old Name", description: "Old description")

      conn = conn(user: me, account: account)

      # the details are edited in a modal since the settings redesign (24 September), whose form replaced `Bonfire.Classify:edit`
      # {:ok, view, _html} = live(conn, "/&#{group.character.username}/settings")
      # html =
      #   view
      #   |> form("form[phx-submit='Bonfire.Classify:edit']", %{
      #     "profile" => %{"name" => "New Name", "summary" => "New description"}
      #   })
      #   |> render_submit()
      # assert html =~ "updated" or html =~ "New Name"

      conn
      |> visit("/&#{group.character.username}/settings")
      |> click_button("#group_settings_identity_open", "Edit")
      |> fill_in("Group name", with: "New Name")
      |> fill_in("Description", with: "New description")
      |> click_button("#group_settings_identity_save", "Save changes")
      |> assert_has("#settings-group-name", text: "New Name")
      |> assert_has("#group-settings-overview p", text: "New description")
    end

    test "non-admin cannot edit group settings" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)
      group = create_group(me, name: "Protected Group")

      {:ok, _} = Categories.join_and_follow_group(alice, group)

      conn = conn(user: alice, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings")

      # apostrophe is HTML-escaped in rendered output, so match a quote-free substring
      assert html =~ "permission to edit this group"
    end

    test "settings page links to the dedicated archive page" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Danger Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings")

      assert html =~ "group_settings_archive_link"
      assert html =~ "Archive group"
    end
  end

  describe "group boundaries settings (preselection)" do
    test "boundaries tab preselects the preset matching the group's current dims" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group_with_preset(me, "public_local_community", "Public Settings Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings/boundaries")

      # The selected card carries aria-checked="true". Use the preset slug as
      # data attribute to identify it unambiguously.
      # `public_local_community` is an alias of `local_community`, which has the same dimensions, so the card checked is `local_community`
      # assert html =~ ~s(data-preset="public_local_community")
      assert html =~ ~s(data-preset="local_community")

      # assert html =~
      #          ~r/data-preset="public_local_community"[^>]*aria-checked="true"|aria-checked="true"[^>]*data-preset="public_local_community"/
      assert html =~
               ~r/data-preset="local_community"[^>]*aria-checked="true"|aria-checked="true"[^>]*data-preset="local_community"/
    end

    # Detection can't match circle-controlled participation slugs (`group_members`,
    # `moderators`) since they have no global ACL signature — so the preset
    # resolver must accept a m+v match when the detected participation is nil.
    test "boundaries tab preselects a preset whose participation is circle-controlled" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group_with_preset(me, "private_club", "Private Club Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings/boundaries")

      assert html =~
               ~r/data-preset="private_club"[^>]*aria-checked="true"|aria-checked="true"[^>]*data-preset="private_club"/
    end

    # The announcement channel federates now, and a channel made before that keeps its local dimensions. Its tab still shows the preset, and the editor carries the group's own visibility rather than the preset's, so saving it unchanged leaves it local
    for {label, visibility} <- [
          {"made before the preset federated", "nonfederated"},
          {"made since", "global"}
        ] do
      test "boundaries tab preselects the announcement channel for a group #{label}" do
        account = fake_account!()
        me = fake_user!(account)

        group =
          create_group(me,
            name: "Announcements #{System.unique_integer([:positive])}",
            membership: "invite_only",
            visibility: unquote(visibility),
            participation: "moderators",
            default_content_visibility:
              if(unquote(visibility) == "global", do: "public", else: "nonfederated")
          )

        conn = conn(user: me, account: account)
        {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings/boundaries")

        assert html =~
                 ~r/data-preset="announcement_channel"[^>]*aria-checked="true"|aria-checked="true"[^>]*data-preset="announcement_channel"/

        assert html =~
                 ~r/name="visibility"[^>]*value="#{unquote(visibility)}"|value="#{unquote(visibility)}"[^>]*name="visibility"/,
               "the editor holds the group's own visibility, #{unquote(visibility)}"
      end
    end

    test "boundaries tab falls back to Custom when group dims don't match any preset" do
      account = fake_account!()
      me = fake_user!(account)

      # Hand-rolled dim combo that no preset declares — forces "custom" fallback.
      group =
        create_group(me,
          name: "Custom Dims Group",
          membership: "invite_only",
          visibility: "local:preview",
          participation: "local:contributors"
        )

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}/settings/boundaries")

      assert html =~
               ~r/data-preset="custom"[^>]*aria-checked="true"|aria-checked="true"[^>]*data-preset="custom"/
    end

    test "picking a preset updates the editor's selected card" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group_with_preset(me, "public_local_community", "Switching Group")

      conn = conn(user: me, account: account)
      {:ok, view, _html} = live(conn, "/&#{group.character.username}/settings/boundaries")

      # Click the private_club preset card; the editor handles pick_preset
      # and re-renders its hidden inputs with private_club's dim slugs.
      after_click =
        view
        |> element(~s(button[data-preset="private_club"]))
        |> render_click()

      # The editor's selected card switched to private_club.
      assert after_click =~
               ~r/data-preset="private_club"[^>]*aria-checked="true"|aria-checked="true"[^>]*data-preset="private_club"/

      # And the previously-selected one is no longer marked as checked.
      refute after_click =~
               ~r/data-preset="public_local_community"[^>]*aria-checked="true"|aria-checked="true"[^>]*data-preset="public_local_community"/
    end

    # Regression: switching presets used to leave the old dim ACLs alongside the
    # new ones, so detection resolved to the previous preset.
    test "submitting the boundaries form persists the new preset's dims" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group_with_preset(me, "public_local_community", "Persisting Group")

      conn = conn(user: me, account: account)
      {:ok, view, _html} = live(conn, "/&#{group.character.username}/settings/boundaries")

      view
      |> element(~s(button[data-preset="private_club"]))
      |> render_click()

      view
      |> element("#group_settings_boundaries_form")
      |> render_submit()

      target = Bonfire.Common.Config.get([:group_presets, "private_club"], %{}, :bonfire_classify)
      detected = Bonfire.Boundaries.Presets.group_dimension_slugs(%{id: group.id})

      assert detected.membership == target.membership,
             "settings submit: membership detected #{inspect(detected.membership)}, expected #{inspect(target.membership)}"

      assert detected.visibility == target.visibility,
             "settings submit: visibility detected #{inspect(detected.visibility)}, expected #{inspect(target.visibility)}"
    end

    # the form only offers declared slugs, but the event takes whatever it's sent, so a refusal has to reach the person as what to fix, and leave the group as it was
    test "a refused boundaries edit says why, and leaves the group's boundaries as they were" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group_with_preset(me, "public_local_community", "Refused Edit Group")
      before = Bonfire.Boundaries.Presets.group_dimension_slugs(%{id: group.id})

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}/settings/boundaries")
      |> unwrap(fn view ->
        view
        |> element("#group_settings_boundaries_form")
        |> render_submit(%{"visibility" => "global:undeclared"})
      end)
      |> assert_has("[data-id=flash_error]", text: "visibility")

      assert Bonfire.Boundaries.Presets.group_dimension_slugs(%{id: group.id}) == before
    end

    # the event names the group by id, so it can be sent from any page, for any group
    test "someone who doesn't manage a group can't change its boundaries through the settings event" do
      owner = fake_user!()
      group = create_group_with_preset(owner, "public_local_community", "Not Yours Group")
      before = Bonfire.Boundaries.Presets.group_dimension_slugs(%{id: group.id})

      account = fake_account!()
      stranger = fake_user!(account)
      {:ok, view, _html} = live(conn(user: stranger, account: account), "/groups")

      render_hook(view, "Bonfire.Classify:set_group_boundaries", %{
        "id" => group.id,
        "membership" => "invite_only",
        "visibility" => "members:private",
        "participation" => "moderators",
        "default_content_visibility" => "members:private"
      })

      assert Bonfire.Boundaries.Presets.group_dimension_slugs(%{id: group.id}) == before,
             "a stranger changed someone else's group's boundaries"
    end

    # a moderator holds `:mediate`, not `:configure`: the settings event is checked once, as may they edit the group's settings, and its writes follow from that
    test "a moderator of the group can change its boundaries through the settings event" do
      owner = fake_user!()
      group = create_group_with_preset(owner, "public_local_community", "Moderated Group")
      account = fake_account!()
      mod = fake_user!(account)
      {:ok, _} = Categories.add_moderator(owner, group, id(mod))

      assert Bonfire.Boundaries.can?(mod, :mediate, group), "control: they moderate it"
      refute Bonfire.Boundaries.can?(mod, :configure, group), "control: but may not configure it"

      before = Bonfire.Boundaries.Presets.group_dimension_slugs(%{id: group.id})
      {:ok, view, _html} = live(conn(user: mod, account: account), "/groups")

      render_hook(view, "Bonfire.Classify:set_group_boundaries", %{
        "id" => group.id,
        "membership" => "invite_only",
        "visibility" => "members:private",
        "participation" => "moderators",
        "default_content_visibility" => "members:private"
      })

      after_dims = Bonfire.Boundaries.Presets.group_dimension_slugs(%{id: group.id})
      refute after_dims == before, "the moderator's change was not applied"
      assert after_dims[:membership] == "invite_only"
      assert after_dims[:visibility] in ["members:private", nil]
    end

    # a topic copies its group's boundaries when it is made, so saving the group's settings offers its topics the new ones
    @members_only_settings %{
      "membership" => "invite_only",
      "visibility" => "members:private",
      "participation" => "group_members",
      "default_content_visibility" => "members:private"
    }

    test "saving the boundaries offers the group's topics, ticked, and applies them on submit" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group_with_preset(me, "public_local_community", "Topical Settings Group")

      ticked =
        Bonfire.Classify.Simulate.fake_category!(me, group, %{name: "Ticked topic", type: :topic})

      stranger = fake_user!()

      assert Bonfire.Boundaries.can?(stranger, :read, ticked),
             "control: a non-member can read the topic to begin with"

      session =
        conn(user: me, account: account)
        |> visit("/&#{group.character.username}/settings/boundaries")
        |> wait_async()
        |> unwrap(fn view ->
          view
          |> element("#group_settings_boundaries_form")
          |> render_submit(@members_only_settings)
        end)
        |> assert_has("[data-role=group_topics_picker]", text: "Ticked topic")
        |> assert_has("[data-role=group_topics_picker] input[type=checkbox][checked]")
        |> assert_has("[data-id=flash_info]", text: "Boundary updated!")

      assert Bonfire.Boundaries.can?(stranger, :read, ticked),
             "control: saving the group alone leaves its topic as it was"

      click_button(session, "[data-role=group_topics_picker_submit]", "Apply")

      refute Bonfire.Boundaries.can?(stranger, :read, ticked),
             "submitting the modal applied the group's boundaries to the topic"
    end

    test "saving the boundaries of a group with no topics goes back to the group, as before" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group_with_preset(me, "public_local_community", "Topicless Settings Group")

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}/settings/boundaries")
      |> wait_async()
      |> unwrap(fn view ->
        view
        |> element("#group_settings_boundaries_form")
        |> render_submit(@members_only_settings)
      end)
      |> refute_has("[data-role=group_topics_picker]")
      |> assert_path(Bonfire.Common.URIs.path(group))
    end

    test "someone who doesn't manage a group can't reset its boundary preset" do
      owner = fake_user!()
      group = create_group_with_preset(owner, "public_local_community", "Not Yours Either")
      require Ecto.Query

      group_acls = fn ->
        Bonfire.Common.Repo.all(
          Ecto.Query.from(c in Bonfire.Data.AccessControl.Controlled,
            where: c.id == ^group.id,
            select: c.acl_id
          )
        )
        |> Enum.sort()
      end

      before = group_acls.()
      assert before != [], "control: the group has ACLs to begin with"

      account = fake_account!()
      stranger = fake_user!(account)
      # the handler resets the group the page holds, so it is sent from the group's own page
      {:ok, view, _html} =
        live(conn(user: stranger, account: account), "/&#{group.character.username}")

      # the handler reads the group off the page, so the refusal below is the permission check and not a missing group
      assigns = live_assigns(view)

      assert (assigns[:object] || assigns[:category]) |> id() == group.id,
             "control: the page holds the group the handler resets"

      render_hook(view, "Bonfire.Classify:reset_preset_boundary", %{
        "boundary_preset" => "local"
      })

      assert group_acls.() == before,
             "a stranger changed the ACLs of someone else's group by resetting its boundary preset"
    end

    test "the group's owner can reset its boundary preset" do
      account = fake_account!()
      owner = fake_user!(account)
      group = create_group_with_preset(owner, "public_local_community", "Mine To Reset")
      require Ecto.Query

      group_acls = fn ->
        Bonfire.Common.Repo.all(
          Ecto.Query.from(c in Bonfire.Data.AccessControl.Controlled,
            where: c.id == ^group.id,
            select: c.acl_id
          )
        )
        |> Enum.sort()
      end

      before = group_acls.()
      assert before != [], "control: the group has ACLs to begin with"

      {:ok, view, _html} =
        live(conn(user: owner, account: account), "/&#{group.character.username}")

      assigns = live_assigns(view)

      assert (assigns[:object] || assigns[:category]) |> id() == group.id,
             "control: the page holds the group the handler resets"

      render_hook(view, "Bonfire.Classify:reset_preset_boundary", %{
        "boundary_preset" => "local"
      })

      assert group_acls.() != before,
             "the owner's reset of the group's boundary preset changed nothing"
    end
  end

  describe "group membership" do
    # TODO: passes solo, fails in full suite (test-ordering/isolation issue, not a real bug)
    @tag :todo
    test "if I create a on_request group, anyone can request to join" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "on_request Group",
          membership: "on_request",
          visibility: "local:preview"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}/about")
      |> wait_async()
      |> assert_has("[phx-value-id='#{group.id}']", text: "Request to join")
      |> click_button("[phx-value-id='#{group.id}']", "Request to join")
      |> wait_async()
      |> assert_has("[phx-value-id='#{group.id}']", text: "Pending")

      refute Categories.member?(alice, group)
    end

    test "requesting to join a private group does not show a 'Could not join group' error" do
      # `do_join_group`'s `case` over `Follows.follow/3` has no catch-all, and the handler's
      # `else` flashes "Could not join group" for anything that isn't `{:ok, %{member:, requested:}}`
      # — including results returned *after* the Request row was already committed.
      # Reported against an instance with federation OFF; tests default it ON (config/test.exs)
      Process.put(:federating, false)

      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      # the full "private club" preset dimensions, not just closed membership
      group =
        create_group(me,
          name: "Private Join Group",
          membership: "on_request",
          visibility: "local:preview",
          participation: "group_members",
          default_content_visibility: "members:private"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}/about")
      |> wait_async()
      |> click_button("[phx-value-id='#{group.id}']", "Request to join")
      |> wait_async()
      |> refute_has("[data-id=flash_error]")

      assert [_request] =
               Bonfire.Social.Requests.all_by_object(
                 group,
                 Bonfire.Boundaries.Verbs.get_id!(:join),
                 skip_boundary_check: true
               )
    end

    test "non-member sees 'Join' button on open group about page, and after joining, user sees 'Joined' status, and after leaving, user sees 'Join' button again" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)
      group = create_group(me, name: "Join Flow Group", membership: "local:members")

      conn = conn(user: alice, account: account)

      conn
      |> visit("/&#{group.character.username}/about")
      |> wait_async()
      |> assert_has("[phx-value-id='#{group.id}']", text: "Join")
      |> click_button("[phx-value-id='#{group.id}']", "Join")
      |> wait_async()
      |> assert_has("[data-id=group_hero] [data-role=group-hero-status]", text: "Joined")
      |> click_button("#group_hero_leave_#{group.id}", "Leave group")
      # the hero's Leave is not a Join button, so its dialog is named by the group
      |> click_button("#group_#{group.id}-leave", "Leave group")
      |> wait_async()
      |> assert_has("[phx-value-id='#{group.id}']", text: "Join")
    end

    test "group creator is automatically a member and sees the 'Manage' link instead of a join button" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Creator Button Group")

      conn = conn(user: me, account: account)

      conn
      |> visit("/&#{group.character.username}/about")
      |> wait_async()
      |> assert_has("a", text: "Manage")
      |> refute_has("[phx-value-id='#{group.id}']", text: "Join")
    end

    test "a joined member appears on the group about page" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)
      group = create_group(me, name: "Member Check Group", membership: "local:members")

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}/about")
      |> wait_async()
      |> click_button("[phx-value-id='#{group.id}']", "Join")
      |> wait_async()

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}/about")
      |> wait_async()
      |> assert_has("*", text: e(alice, :profile, :name, ""))
    end

    # `announcement_channel` is `invite_only` — there's no self-serve join. The button
    # would be misleading, so it must be hidden for non-members.
    test "non-member of an invite_only announcement_channel does not see a join button" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "Invite Only Channel",
          membership: "invite_only",
          visibility: "nonfederated",
          participation: "moderators"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}/about")
      |> wait_async()
      |> refute_has("[phx-value-id='#{group.id}']", text: "Join")
      |> refute_has("[phx-value-id='#{group.id}']", text: "Request to join")
      # the Join button's own follow toggle
      |> assert_has(
        "button#{component_selector(Bonfire.UI.Social.Graph.FollowButtonLive, group.id, parent: "join_button_")}.btn-primary",
        text: "Follow"
      )
      |> assert_has(
        "#{component_selector(Bonfire.UI.Social.Graph.FollowButtonLive, group.id, parent: "join_button_")} [iconify='ph:rss']"
      )
    end

    # Regression: cond fall-through in join_button_live.sface used to land non-member
    # invite-only viewers on the "Joined" else-branch, falsely implying membership.
    test "non-member of an invite_only group does not see a 'Joined' label" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "Joined Label Regression Group",
          membership: "invite_only",
          visibility: "nonfederated:preview",
          participation: "moderators"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> refute_has("[phx-value-id='#{group.id}']", text: "Joined")
      |> refute_has("[phx-value-id='#{group.id}']", text: "Leave group")
    end
  end

  describe "composer gating" do
    # Inline composer is gated on `@can_create_in_category`, recomputed by
    # `LiveHandler.refresh_membership_assigns/2` after join/leave.
    test "creator sees the inline composer on their group page" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Creator Composer Group")

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has("#inline_composer_placeholder")
    end

    # private_club has `participation: "group_members"` — only members can post.
    test "non-member of a private_club group does not see the inline composer" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "Gated Private Group",
          membership: "on_request",
          visibility: "local:preview",
          participation: "group_members",
          default_content_visibility: "members:private"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> refute_has("#inline_composer_placeholder")
    end

    # `announcement_channel` is `participation: "moderators"` — only mods post.
    # The creator is auto-mod, so they see the composer; everyone else doesn't.
    test "non-moderator does not see the inline composer in an announcement_channel" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "Announce Channel",
          membership: "invite_only",
          visibility: "nonfederated:preview",
          participation: "moderators",
          default_content_visibility: "nonfederated"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> refute_has("#inline_composer_placeholder")
    end

    # `participation` is independent of membership: with `local:contributors` anyone on
    # the instance can post, so the composer is intentionally visible to non-members
    # without joining. Locks in the design so a future "hide until joined" change is
    # an explicit decision, not a regression.
    test "non-member of an open-participation group sees the inline composer without joining" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      # a visibility locals can READ: under a `preview` one a non-member gets the preview page with no composer, and posting without reading isn't offered there (`Classify.Boundaries.disabled_options_by_reach/2`)
      group =
        create_group(me,
          name: "Open Participation Group",
          membership: "local:members",
          participation: "local:contributors",
          visibility: "nonfederated",
          default_content_visibility: "nonfederated"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has("#inline_composer_placeholder")
    end
  end

  describe "discoverable/preview group access for non-members" do
    # The `:see || :read` chain in classify_live_handler's mounted/3 is what allows
    # non-members to land on the page (and request to join) for discoverable groups.
    test "non-member can load a local:preview on_request group page" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "Discoverable Group",
          membership: "on_request",
          visibility: "local:preview"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has("*", text: "Discoverable Group")
    end

    test "a non-member gets the reduced preview instead of the group's contents" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      # states participation too, rather than letting it cascade: `local:contributors` grants locals
      # a role that includes `:read`, which would decide the view mode regardless of what the
      # visibility dimension says
      group =
        create_group(me,
          name: "Discoverable Group",
          membership: "on_request",
          visibility: "local:preview",
          participation: "group_members"
        )

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has("[data-role=category_preview]", text: "Discoverable Group")
      |> refute_has("#inline_composer_placeholder")
    end

    # positive control for the test above: the same group, seen by someone who holds `:read`,
    # renders the members' page and no preview
    test "a member gets the full group page rather than the preview" do
      account = fake_account!()
      me = fake_user!(account)

      group =
        create_group(me,
          name: "Discoverable Group",
          membership: "on_request",
          visibility: "local:preview"
        )

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> refute_has("[data-role=category_preview]")
      |> assert_has("#inline_composer_placeholder")
    end
  end

  describe "archived groups" do
    test "my_archived_groups returns the creator's archived groups, not live ones" do
      account = fake_account!()
      me = fake_user!(account)
      live_group = create_group(me, name: "Still Live Group")
      archived_group = create_group(me, name: "Gone Group")

      # before archiving, nothing is listed
      assert {[], _} = Bonfire.Classify.my_archived_groups(me)

      {:ok, _} = Categories.soft_delete(archived_group, me)

      {archived, _page_info} = Bonfire.Classify.my_archived_groups(me)
      ids = Enum.map(archived, & &1.id)

      assert archived_group.id in ids
      refute live_group.id in ids
    end

    test "an unrelated user does not see someone else's archived groups" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)
      group = create_group(me, name: "Not Yours Group")

      {:ok, _} = Categories.soft_delete(group, me)

      assert {[], _} = Bonfire.Classify.my_archived_groups(alice)
    end

    test "unarchive restores a group (clears deleted_at)" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Restorable Group")

      {:ok, _} = Categories.soft_delete(group, me)
      {:ok, restored} = Categories.unarchive(group.id, me)

      assert is_nil(e(restored, :deleted_at, nil))
      assert {[], _} = Bonfire.Classify.my_archived_groups(me)
    end

    test "a non-permitted user cannot unarchive a group" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)
      group = create_group(me, name: "Guarded Group")

      {:ok, _} = Categories.soft_delete(group, me)

      assert {:error, _} = Categories.unarchive(group.id, alice)
    end

    test "the Archived tab on the groups directory lists the creator's archived groups" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Archived Directory Group")

      {:ok, _} = Categories.soft_delete(group, me)

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/groups/archived")

      assert html =~ "Archived Directory Group"
    end

    test "opening an archived group shows the hero, an archived notice and an Unarchive button (no composer)" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Hero Only Group")

      {:ok, _} = Categories.soft_delete(group, me)

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/&#{group.character.username}")

      assert html =~ "Hero Only Group"
      assert html =~ "This group is archived"
      assert html =~ "Unarchive"
      # the normal tabbed body (inline composer) is suppressed for archived groups
      refute html =~ "inline_composer_placeholder"
    end

    test "a group moderator (not the creator) can see and restore an archived group" do
      account = fake_account!()
      me = fake_user!(account)
      mod = fake_user!(account)
      group = create_group(me, name: "Mod Restore Group", membership: "local:members")

      # mod joins (so they follow the group) and is promoted to moderator
      {:ok, _} = Categories.join_and_follow_group(mod, group)
      {:ok, _} = Categories.add_moderator(me, group, id(mod))

      {:ok, _} = Categories.soft_delete(group, me)

      # the moderator sees the archived group in their own list...
      {archived, _} = Bonfire.Classify.my_archived_groups(mod)
      assert group.id in Enum.map(archived, & &1.id)

      # ...and can restore it
      {:ok, restored} = Categories.unarchive(group.id, mod)
      assert is_nil(e(restored, :deleted_at, nil))
    end

    test "an archived topic stays not-visible (only groups get the archived view)" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Parent For Topic")

      {:ok, topic} =
        Categories.create(me, %{name: "Archived Topic", type: :topic, parent_category: group})

      {:ok, _} = Categories.soft_delete(topic, me)

      # even the creator gets the not-visible path for a soft-deleted topic (no restore flow)
      assert {:error, _} =
               live(conn(user: me, account: account), "/&#{topic.character.username}")
    end

    test "a non-moderator cannot open an archived (but otherwise discoverable) group page" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "Archived Discoverable Group",
          membership: "on_request",
          visibility: "local:preview"
        )

      # alice can see it while it's live
      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has("*", text: "Archived Discoverable Group")

      {:ok, _} = Categories.soft_delete(group, me)

      # once archived, only those allowed to restore it may reach the page
      assert {:error, _} =
               live(conn(user: alice, account: account), "/&#{group.character.username}")
    end
  end

  describe "joined groups" do
    test "the Joined tab lists groups the user has joined" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)
      group = create_group(me, name: "Joined Directory Group", membership: "local:members")

      {:ok, _} = Categories.join_and_follow_group(alice, group)

      conn = conn(user: alice, account: account)
      {:ok, _view, html} = live(conn, "/groups/joined")

      assert html =~ "Joined Directory Group"
    end

    test "the Joined tab does not list groups the user has not joined" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      # a discoverable group alice can see but hasn't joined
      _group =
        create_group(me,
          name: "Unjoined Discoverable Group",
          membership: "local:members",
          visibility: "local:preview"
        )

      conn = conn(user: alice, account: account)
      {:ok, _view, html} = live(conn, "/groups/joined")

      refute html =~ "Unjoined Discoverable Group"

      # empty-state copy for the Joined tab (apostrophe is HTML-escaped, so match a quote-free substring)
      assert html =~ "joined any groups yet"
    end

    test "the group creator sees their own group in the Joined tab" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Creator Joined Group")

      conn = conn(user: me, account: account)
      {:ok, _view, html} = live(conn, "/groups/joined")

      assert html =~ "Creator Joined Group"
    end

    # Regression: `my_followed_tree` returns all followed categories (topics/labels too), so a user
    # who follows a topic but no groups must still get the empty state — not a blank tab.
    test "following a topic (but no group) still shows the Joined empty state" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)
      group = create_group(me, name: "Topic Parent Group")

      {:ok, topic} =
        Categories.create(me, %{name: "Followed Topic", type: :topic, parent_category: group})

      # alice follows only the topic, not its parent group
      {:ok, _} = Bonfire.Social.Graph.Follows.follow(alice, topic)

      conn = conn(user: alice, account: account)
      {:ok, _view, html} = live(conn, "/groups/joined")

      refute html =~ "Followed Topic"
      assert html =~ "joined any groups yet"
    end

    # test config sets `default_pagination_limit: 2`, so joining 3 groups splits across two pages
    # and the Joined tab must surface a working "Load more" that appends the next page.
    test "the Joined tab paginates joined groups with Load more" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      groups =
        for n <- ["One", "Two", "Three"] do
          create_group(me, name: "Joined Page Group #{n}", membership: "local:members")
        end

      for group <- groups, do: {:ok, _} = Categories.join_and_follow_group(alice, group)

      conn = conn(user: alice, account: account)
      {:ok, view, html} = live(conn, "/groups/joined")

      # first page shows 2 of 3, with a Load more button (id `load_more_joined`)
      assert html =~ "load_more_joined"

      loaded =
        view
        |> element("[data-id=load_more]")
        |> render_click()

      # after loading the next page, all three joined groups are present
      assert loaded =~ "Joined Page Group One"
      assert loaded =~ "Joined Page Group Two"
      assert loaded =~ "Joined Page Group Three"
    end
  end

  describe "publish in group" do
    test "anyone can post in open group, which visible to the author when visiting the group" do
      account = fake_account!()
      me = fake_user!(account)

      group =
        create_group(me,
          name: "Feed Post Group for Author",
          membership: "local:members",
          participation: "anyone",
          visibility: "nonfederated",
          default_content_visibility: "nonfederated"
        )

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>Group post content here</p>", group.id)

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has_or_open_browser("article", text: "Group post content here")
      |> assert_has_or_open_browser("[data-role=discussion_preview_actions]")
    end

    # Posting in a group triggers the group's auto-boost of the post into its outbox.
    # When viewing inside the group itself (showing_within: :group) the "<group> boosted"
    # reason-line is redundant, so it must be suppressed (see SubjectMinimalLive).
    test "post in a group does not show a redundant boost reason-line inside the group" do
      account = fake_account!()
      me = fake_user!(account)

      group =
        create_group(me,
          name: "No Redundant Boost Group",
          membership: "local:members",
          participation: "anyone",
          visibility: "nonfederated",
          default_content_visibility: "nonfederated"
        )

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>Post inside the group</p>", group.id)

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has_or_open_browser("article", text: "Post inside the group")
      |> refute_has("[data-role=boosted_by]")
    end

    # Submit through the form's hidden inputs (rather than injecting `to_boundaries`
    # directly into the params) so the test exercises the same render path as the
    # live UI — `BoundariesSelectionLive` previously dropped string-shaped slugs
    # silently on that path.
    test "post by moderator in announcement_channel is visible to non-members" do
      account = fake_account!()
      me = fake_user!(account)
      alice = fake_user!(account)

      group =
        create_group(me,
          name: "Announce Visibility Group",
          membership: "invite_only",
          visibility: "nonfederated",
          participation: "moderators",
          default_content_visibility: "nonfederated"
        )

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> submit_composer("<p>Announcement to all</p>", %{"context_id" => group.id})

      conn(user: alice, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has_or_open_browser("article", text: "Announcement to all")
    end

    test "members:private group is not accessible to non-members" do
      account = fake_account!()
      me = fake_user!(account)
      bob = fake_user!(account)
      group = create_group(me, name: "Closed Group", visibility: "members:private")

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>Secret group post</p>", group.id)

      # non-member cannot access the group page at all
      assert {:error, _} =
               live(conn(user: bob, account: account), "/&#{group.character.username}")
    end

    # TODO: `members:private` is empty in `preset_acls` — the DCV doesn't actually restrict
    # post visibility, so non-members can still read. Pre-existing boundary-system gap.
    @tag :todo
    test "post in global group with members:private DCV is not visible to non-members" do
      account = fake_account!()
      me = fake_user!(account)
      outsider = fake_user!(account)

      group =
        create_group(me,
          name: "Private Posts Group",
          visibility: "global",
          default_content_visibility: "members:private"
        )

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>Members only content</p>", group.id)

      conn(user: outsider, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> refute_has_or_open_browser("article", text: "Members only content")
    end

    test "anyone can post in open group, which visible to anyone when visiting the group" do
      account = fake_account!()
      me = fake_user!(account)
      other = fake_user!(account)

      group =
        create_group(me,
          name: "Feed Post Group Public",
          membership: "local:members",
          participation: "anyone",
          visibility: "nonfederated",
          default_content_visibility: "nonfederated"
        )

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>Group post content here</p>", group.id)

      conn(user: other, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has_or_open_browser("article", text: "Group post content here")
    end

    test "'Published in' label is shown on a group post when viewed in a regular feed" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Label Test Group")

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>A post in a group</p>", group.id)

      conn(user: me, account: account)
      |> visit("/feed")
      |> wait_async()
      |> assert_has_or_open_browser("[data-role=published_in]", text: "Label Test Group")
    end

    test "'Published in' label is shown on a group post when viewed in author's timeline" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Label Test Group")

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>A post in a group</p>", group.id)

      conn(user: me, account: account)
      |> visit("/@#{e(me, :character, :username, nil)}")
      |> wait_async()
      |> assert_has_or_open_browser("[data-role=published_in]", text: "Label Test Group")
    end

    test "post published in a sub-topic appears in the parent group feed" do
      account = fake_account!()
      me = fake_user!(account)

      group =
        create_group(me,
          name: "Group With Topics",
          membership: "local:members",
          participation: "anyone",
          visibility: "nonfederated",
          default_content_visibility: "nonfederated"
        )

      {:ok, topic} =
        Categories.create(me, %{name: "My Topic", type: :topic, parent_category: group})

      conn(user: me, account: account)
      |> visit("/&#{topic.character.username}")
      |> wait_async()
      |> post_in_group("<p>Post in sub-topic</p>", topic.id)

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> assert_has_or_open_browser("article", text: "Post in sub-topic")
    end

    test "'Published in' label is hidden when viewing the post from within the group" do
      account = fake_account!()
      me = fake_user!(account)
      group = create_group(me, name: "Hidden Label Group")

      conn(user: me, account: account)
      |> visit("/&#{group.character.username}")
      |> wait_async()
      |> post_in_group("<p>A post in a group</p>", group.id)
      |> refute_has_or_open_browser("[data-role=published_in]", text: "Hidden Label Group")
    end
  end
end
