defmodule Bonfire.UI.Groups.ComposerAudiencePickerTest do
  use Bonfire.UI.Groups.ConnCase, async: false
  @moduletag :ui

  test "a short list of audiences has no search field, and each says who it reaches" do
    account = fake_account!()
    user = fake_user!(account)
    group = Bonfire.Classify.Simulate.fake_group!(user, %{name: "Only collective"})
    {:ok, _} = Bonfire.Boundaries.Circles.create(user, "Close friends")

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      open_menu(composer, "composer_visibility_picker")
      assert has_element?(composer, "[data-audience-group='#{group.id}']")
      refute has_element?(composer, "#composer_visibility_picker_search")

      for slug <- Bonfire.Boundaries.Presets.preset_order() do
        assert has_element?(
                 composer,
                 "[data-audience-preset='#{slug}']",
                 Bonfire.Boundaries.Presets.for_preset(slug).description
               )
      end

      composer |> element("[data-audience-group='#{group.id}']") |> render_click()

      offered =
        composer
        |> render()
        |> Floki.parse_document!()
        |> Floki.attribute("[data-group-audience]", "data-group-audience")

      assert "moderators" in offered

      for slug <- offered do
        assert has_element?(
                 composer,
                 "[data-group-audience='#{slug}']",
                 Bonfire.Boundaries.Presets.dimension_meta(:default_content_visibility, slug).description
               )
      end

      render(view)
    end)
  end

  test "choosing an audience closes the menu, while circles keep it open to pick several" do
    account = fake_account!()
    user = fake_user!(account)
    {:ok, circle} = Bonfire.Boundaries.Circles.create(user, "Close friends")

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_visibility_picker")

      # both open above the page, not cut off by the composer
      assert has_element?(
               composer,
               "#composer_visibility_picker[data-close-on-inside-click=true][data-top-layer=true]"
             )

      assert has_element?(composer, "#composer_audience_picker[data-top-layer=true]")
      assert has_element?(composer, "[data-audience-circle='#{circle.id}'][data-keep-open]")
      refute has_element?(composer, "[data-audience-preset][data-keep-open]")

      assert has_element?(composer, "[data-audience-preset] [iconify='ph:eye-duotone']")

      composer
      |> element("[data-audience-preset]", "Follows")
      |> render_click()

      # the button shows the same icon as the choice
      assert has_element?(
               composer,
               "#composer_visibility_picker_trigger [iconify='ph:eye-duotone']"
             )

      render(view)
    end)
  end

  test "audiences, circles and groups are only loaded once each picker is opened" do
    account = fake_account!()
    user = fake_user!(account)
    {:ok, circle} = Bonfire.Boundaries.Circles.create(user, "Lazy circle")
    group = Bonfire.Classify.Simulate.fake_group!(user, %{name: "Lazy loading collective"})

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      refute has_element?(composer, "[data-audience-group='#{group.id}']")
      refute has_element?(composer, "[data-audience-preset]")
      refute has_element?(composer, "[data-audience-circle='#{circle.id}']")

      open_menu(composer, "composer_audience_picker")
      assert has_element?(composer, "[data-audience-group='#{group.id}']")
      refute has_element?(composer, "[data-audience-preset]")

      open_menu(composer, "composer_visibility_picker")
      assert has_element?(composer, "[data-audience-preset=public]")
      assert has_element?(composer, "[data-audience-circle='#{circle.id}']")
      render(view)
    end)
  end

  test "a chosen group survives minimising, and returning to your profile clears it" do
    account = fake_account!()
    user = fake_user!(account)

    group =
      Bonfire.Classify.Simulate.fake_group!(user, %{
        name: "Needle design collective",
        membership: "on_request",
        visibility: "nonfederated:preview",
        participation: "group_members",
        default_content_visibility: "members:private"
      })

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      assert has_element?(composer, "#composer_audience_picker_trigger")

      composer
      |> element("#smart_input_form")
      |> render_change(%{
        "post" => %{"post_content" => %{"html_body" => "Keep this draft"}},
        "_target" => ["post", "post_content", "html_body"]
      })

      assert has_element?(composer, "#smart_input_container[data-draft=true]")
      open_menu(composer, "composer_audience_picker")

      assert has_element?(
               composer,
               "[data-audience-group='#{group.id}']",
               "Needle design collective"
             )

      refute has_element?(composer, "#composer_audience_picker [data-audience-preset]")
      composer |> element("[data-audience-group='#{group.id}']") |> render_click()
      assert has_element?(composer, "input[name=context_id][value='#{group.id}']")
      assert has_element?(composer, "[data-role=group-composer-audience]", "Group members only")
      # minimising and resuming keeps the group destination
      composer |> element("#minimize_composer_button") |> render_click()
      composer |> element("#composer_draft_bar") |> render_click()
      assert has_element?(composer, "input[name=context_id][value='#{group.id}']")

      assert has_element?(
               composer,
               "#composer_audience_picker_trigger",
               "Needle design collective"
             )

      composer |> element("[data-role=post_in_profile]") |> render_click()
      refute has_element?(composer, "input[name=context_id][value='#{group.id}']")
      assert has_element?(composer, "#composer_audience_picker_trigger", "Your profile")
      assert has_element?(composer, "#define_permissions")
      assert has_element?(composer, "#smart_input_container[data-draft=true]")
      refute has_element?(composer, "#submit_btn[disabled]")
      render(view)
    end)
  end

  test "personal visibility changes independently of the publication destination" do
    account = fake_account!()
    user = fake_user!(account)

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_visibility_picker")
      composer |> element("[data-audience-preset=local]") |> render_click()
      assert has_element?(composer, "input[name='to_boundaries[]'][value=local]")
      assert has_element?(composer, "#composer_audience_picker_trigger", "Your profile")
      composer |> element("[data-role=post_in_profile]") |> render_click()
      assert has_element?(composer, "input[name='to_boundaries[]'][value=local]")
      refute has_element?(composer, "#composer_visibility_picker [data-audience-group]")
      render(view)
    end)
  end

  test "visibility offers owned circles with participate access and keeps custom boundaries in the menu" do
    account = fake_account!()
    user = fake_user!(account)
    {:ok, circle} = Bonfire.Boundaries.Circles.create(user, "Close friends")
    {:ok, other} = Bonfire.Boundaries.Circles.create(user, "Team")
    # with the presets, enough choices for the search field
    for n <- 1..6, do: {:ok, _} = Bonfire.Boundaries.Circles.create(user, "Filler #{n}")
    {:ok, foreign} = Bonfire.Boundaries.Circles.create(fake_user!(), "Someone else's circle")

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      assert has_element?(
               composer,
               "#composer_visibility_picker #define_permissions",
               "Custom boundaries"
             )

      refute has_element?(composer, "#composer_audience_picker [data-audience-circle]")
      refute has_element?(composer, "[data-audience-circle='#{foreign.id}']")
      open_menu(composer, "composer_visibility_picker")

      composer
      |> element("#composer_visibility_picker_search")
      |> render_change(%{"search" => "Close"})

      assert has_element?(composer, "[data-audience-circle='#{circle.id}']")
      refute has_element?(composer, "[data-audience-circle='#{other.id}']")

      composer
      |> element("#composer_visibility_picker_search")
      |> render_change(%{"search" => "zzz"})

      assert has_element?(
               composer,
               "#composer_visibility_picker [role=status]",
               "No matching audiences"
             )

      composer
      |> element("#composer_visibility_picker_search")
      |> render_change(%{"search" => "Close"})

      composer |> element("[data-audience-circle='#{circle.id}']") |> render_click()
      assert has_element?(composer, "input[name='to_boundaries[]'][value=private]")
      assert has_element?(composer, "input[name='to_circles[#{circle.id}]'][value=participate]")
      assert has_element?(composer, "[data-audience-circle='#{circle.id}'][aria-pressed=true]")

      composer
      |> element("#composer_visibility_picker_search")
      |> render_change(%{"search" => ""})

      composer |> element("[data-audience-circle='#{other.id}']") |> render_click()
      assert has_element?(composer, "input[name='to_circles[#{circle.id}]'][value=participate]")
      assert has_element?(composer, "input[name='to_circles[#{other.id}]'][value=participate]")
      composer |> element("[data-audience-circle='#{circle.id}']") |> render_click()
      refute has_element?(composer, "input[name='to_circles[#{circle.id}]']")
      composer |> element("[data-audience-circle='#{other.id}']") |> render_click()
      assert has_element?(composer, "input[name='to_boundaries[]'][value=private]")

      render_click(composer, "Bonfire.UI.Common.SmartInput:toggle_audience_circle", %{
        "id" => foreign.id
      })

      refute has_element?(composer, "input[name='to_circles[#{foreign.id}]']")
      composer |> element("[data-audience-preset=public]") |> render_click()
      assert has_element?(composer, "input[name='to_boundaries[]'][value=public]")
      render(view)
    end)
  end

  test "saved boundary presets are offered as audiences, and someone else's cannot be forged" do
    account = fake_account!()
    user = fake_user!(account)

    {:ok, mine} =
      Bonfire.Boundaries.Acls.create(%{named: %{name: "Book club preset"}}, current_user: user)

    {:ok, foreign} =
      Bonfire.Boundaries.Acls.create(%{named: %{name: "Not my preset"}},
        current_user: fake_user!()
      )

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_visibility_picker")
      assert has_element?(composer, "[data-audience-preset='#{mine.id}']", "Book club preset")
      refute has_element?(composer, "[data-audience-preset='#{foreign.id}']")

      composer |> element("[data-audience-preset='#{mine.id}']") |> render_click()
      assert has_element?(composer, "input[name='to_boundaries[]'][value='#{mine.id}']")

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_audience", %{"id" => foreign.id})

      refute has_element?(composer, "input[name='to_boundaries[]'][value='#{foreign.id}']")
      assert has_element?(composer, "input[name='to_boundaries[]'][value='#{mine.id}']")
      render(view)
    end)
  end

  test "the selected circle's submitted boundary grants participation without public access" do
    account = fake_account!()
    user = fake_user!(account)
    member = fake_user!()
    outsider = fake_user!()
    {:ok, circle} = Bonfire.Boundaries.Circles.create(user, "Reviewers")

    {:ok, _} =
      Bonfire.Boundaries.Circles.add_to_circles(member.id, circle, skip_boundary_check: true)

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_visibility_picker")
      composer |> element("[data-audience-circle='#{circle.id}']") |> render_click()
      html = composer |> render() |> Floki.parse_document!()
      [boundary] = Floki.attribute(html, "input[name='to_boundaries[]']", "value")
      [role] = Floki.attribute(html, "input[name='to_circles[#{circle.id}]']", "value")

      {:ok, post} =
        Bonfire.Posts.publish(
          current_user: user,
          post_attrs: %{post_content: %{html_body: Faker.Lorem.sentence()}},
          boundary: boundary,
          to_circles: [{circle.id, role}]
        )

      for verb <- [:see, :read, :reply] do
        assert Bonfire.Boundaries.can?(member, verb, post)
        refute Bonfire.Boundaries.can?(outsider, verb, post)
        refute Bonfire.Boundaries.can?(:guest, verb, post)
      end

      render(view)
    end)
  end

  test "a topic of any group is one choice, and returning to personal clears it" do
    account = fake_account!()
    user = fake_user!(account)
    group = Bonfire.Classify.Simulate.fake_group!(user, %{name: "First topic collective"})
    other_group = Bonfire.Classify.Simulate.fake_group!(user, %{name: "Second topic collective"})

    topic =
      Bonfire.Classify.Simulate.fake_category!(user, group, %{
        type: :topic,
        name: "Design feedback"
      })

    other_topic =
      Bonfire.Classify.Simulate.fake_category!(user, other_group, %{
        type: :topic,
        name: "Planning"
      })

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      composer |> element("[data-audience-group='#{group.id}']") |> render_click()
      assert has_element?(composer, "[data-audience-group='#{group.id}'][aria-pressed=true]")
      composer |> element("[data-audience-topic='#{topic.id}']") |> render_click()
      assert has_element?(composer, "input[name=context_id][value='#{topic.id}']")
      assert has_element?(composer, "#composer_audience_picker_trigger", "First topic collective")
      # one tick: the topic's, not its group's too
      assert has_element?(composer, "[data-audience-topic='#{topic.id}'][aria-pressed=true]")
      refute has_element?(composer, "[data-audience-group][aria-pressed=true]")

      composer |> element("[data-audience-topic='#{other_topic.id}']") |> render_click()
      assert has_element?(composer, "input[name=context_id][value='#{other_topic.id}']")

      assert has_element?(
               composer,
               "#composer_audience_picker_trigger",
               "Second topic collective"
             )

      assert has_element?(composer, "#composer_audience_picker_trigger", "Planning")
      refute has_element?(composer, "[data-audience-topic='#{topic.id}'][aria-pressed=true]")

      composer |> element("[data-role=post_in_profile]") |> render_click()
      refute has_element?(composer, "[data-audience-topic][aria-pressed=true]")
      refute has_element?(composer, "input[name=context_id][value='#{other_topic.id}']")
      assert has_element?(composer, "#composer_audience_picker_trigger", "Your profile")
      render(view)
    end)
  end

  test "only joined groups where I can post are listed" do
    account = fake_account!()
    user = fake_user!(account)
    owner = fake_user!()
    attrs = %{membership: "open", visibility: "global", participation: "anyone"}

    joined =
      Bonfire.Classify.Simulate.fake_group!(
        owner,
        Map.put(attrs, :name, "Picker joined collective")
      )

    unjoined =
      Bonfire.Classify.Simulate.fake_group!(
        owner,
        Map.put(attrs, :name, "Picker unjoined collective")
      )

    readonly =
      Bonfire.Classify.Simulate.fake_group!(
        owner,
        Map.merge(attrs, %{name: "Picker announcements", participation: "moderators"})
      )

    {:ok, _} = Bonfire.Classify.Categories.join_group(user, joined)
    {:ok, _} = Bonfire.Classify.Categories.join_group(user, readonly)

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      assert has_element?(composer, "[data-audience-group='#{joined.id}']")
      refute has_element?(composer, "[data-audience-group='#{unjoined.id}']")
      refute has_element?(composer, "[data-audience-group='#{readonly.id}']")
      render(view)
    end)
  end

  test "a group where I can't post is refused when a forged event asks for it" do
    account = fake_account!()
    user = fake_user!(account)
    owner = fake_user!()

    group =
      Bonfire.Classify.Simulate.fake_group!(owner, %{
        name: "Restricted needle collective",
        membership: "on_request",
        visibility: "nonfederated:preview",
        participation: "group_members",
        default_content_visibility: "members:private"
      })

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_audience_group", %{
        "id" => group.id
      })

      refute has_element?(composer, "input[name=context_id][value='#{group.id}']")
      render(view)
    end)
  end

  test "an arrow shows a group's topics, and the chosen group's are open from the start" do
    account = fake_account!()
    user = fake_user!(account)
    chosen = Bonfire.Classify.Simulate.fake_group!(user, %{name: "Chosen collective"})
    other = Bonfire.Classify.Simulate.fake_group!(user, %{name: "Other collective"})
    plain = Bonfire.Classify.Simulate.fake_group!(user, %{name: "No topics collective"})

    for group <- [chosen, other],
        do:
          Bonfire.Classify.Simulate.fake_category!(user, group, %{
            type: :topic,
            name: "Planning"
          })

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      composer |> element("[data-audience-group='#{chosen.id}']") |> render_click()

      assert has_element?(composer, "[data-group-topics='#{chosen.id}'][aria-expanded=true]")
      assert has_element?(composer, "[data-group-topics='#{other.id}'][aria-expanded=false]")
      # opening a group's topics is not a choice, so it leaves the menu open
      assert has_element?(composer, "[data-group-topics='#{other.id}'][data-keep-open]")
      assert has_element?(composer, "[data-audience-group='#{plain.id}']")
      refute has_element?(composer, "[data-group-topics='#{plain.id}']")
      render(view)
    end)
  end

  test "a topic of another group starts from that group's default audience, and going back to the whole group keeps the one I chose" do
    account = fake_account!()
    user = fake_user!(account)
    open_group = Bonfire.Classify.Simulate.fake_group!(user, %{name: "Open collective"})

    private =
      Bonfire.Classify.Simulate.fake_group!(user, %{
        name: "Members collective",
        membership: "on_request",
        visibility: "nonfederated:preview",
        participation: "group_members",
        default_content_visibility: "members:private"
      })

    topic =
      Bonfire.Classify.Simulate.fake_category!(user, private, %{type: :topic, name: "Planning"})

    audience = &"input[name='to_boundaries[]'][value='#{&1}']"

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      composer |> element("[data-audience-group='#{open_group.id}']") |> render_click()
      composer |> element("[data-audience-topic='#{topic.id}']") |> render_click()
      assert has_element?(composer, "input[name=context_id][value='#{topic.id}']")
      assert has_element?(composer, audience.("members:private"))

      # who can see it is written out in a topic too
      assert has_element?(composer, "[data-role=group-composer-audience]", "Group members only")

      composer |> element("[data-group-audience=moderators]") |> render_click()
      composer |> element("[data-audience-group='#{private.id}']") |> render_click()
      assert has_element?(composer, "input[name=context_id][value='#{private.id}']")
      assert has_element?(composer, audience.("moderators"))
      render(view)
    end)
  end

  test "scrolling to the end of the list loads the next groups" do
    account = fake_account!()
    user = fake_user!(account)

    groups =
      for n <- 1..21, do: Bonfire.Classify.Simulate.fake_group!(user, %{name: "Collective #{n}"})

    row = &"[data-audience-group='#{id(&1)}']"

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      assert Enum.count(groups, &has_element?(composer, row.(&1))) == 20
      # however long, this list has no search
      refute has_element?(composer, "#composer_audience_picker_search")

      composer |> element("#composer_audience_picker [data-id=load_more]") |> render_click()
      assert Enum.all?(groups, &has_element?(composer, row.(&1)))
      refute has_element?(composer, "#composer_audience_picker [data-id=load_more]")
      render(view)
    end)
  end

  test "the group I'm posting in is listed even when I haven't joined it" do
    account = fake_account!()
    user = fake_user!(account)

    group =
      Bonfire.Classify.Simulate.fake_group!(fake_user!(), %{
        name: "Open door collective",
        membership: "open",
        visibility: "global",
        participation: "anyone"
      })

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_audience_group", %{
        "id" => group.id
      })

      open_menu(composer, "composer_audience_picker")
      assert has_element?(composer, "[data-audience-group='#{group.id}'][aria-pressed=true]")
      render(view)
    end)
  end

  test "a topic of a group where I can't post is refused" do
    account = fake_account!()
    user = fake_user!(account)
    owner = fake_user!()

    group =
      Bonfire.Classify.Simulate.fake_group!(owner, %{
        name: "Announcements",
        membership: "open",
        visibility: "global",
        participation: "moderators"
      })

    topic =
      Bonfire.Classify.Simulate.fake_category!(owner, group, %{type: :topic, name: "News"})

    {:ok, _} = Bonfire.Classify.Categories.join_group(user, group)

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_audience_group", %{
        "id" => topic.id
      })

      refute has_element?(composer, "input[name=context_id][value='#{topic.id}']")
      render(view)
    end)
  end

  test "a topic stricter than its group is neither listed nor accepted, in the chosen group too" do
    account = fake_account!()
    user = fake_user!(account)
    owner = fake_user!()

    group =
      Bonfire.Classify.Simulate.fake_group!(owner, %{
        name: "Opened up collective",
        membership: "open",
        visibility: "global",
        participation: "moderators"
      })

    strict =
      Bonfire.Classify.Simulate.fake_category!(owner, group, %{type: :topic, name: "News"})

    # opening the group leaves the topics it already has as they were
    :ok =
      Bonfire.Classify.Boundaries.apply_changes(group, owner, %{dims: %{participation: "anyone"}})

    open = Bonfire.Classify.Simulate.fake_category!(owner, group, %{type: :topic, name: "Chat"})
    {:ok, _} = Bonfire.Classify.Categories.join_group(user, group)

    assert Bonfire.Boundaries.can?(user, :see, strict)
    refute Bonfire.Boundaries.can?(user, :create, strict)

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      composer |> element("[data-audience-group='#{group.id}']") |> render_click()
      assert has_element?(composer, "[data-audience-topic='#{open.id}']")
      refute has_element?(composer, "[data-audience-topic='#{strict.id}']")

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_audience_group", %{
        "id" => strict.id
      })

      assert has_element?(composer, "input[name=context_id][value='#{group.id}']")
      render(view)
    end)
  end

  test "a topic beyond the ones loaded with the group keeps the audience I chose" do
    account = fake_account!()
    user = fake_user!(account)
    group = Bonfire.Classify.Simulate.fake_group!(user, %{name: "Large collective"})

    # one more than a page in tests (`pagination_hard_max_limit`), where the composer's 50 is capped
    topics =
      for n <- 1..21,
          do:
            Bonfire.Classify.Simulate.fake_category!(user, group, %{
              type: :topic,
              name: "Topic #{n}"
            })

    %{edges: loaded} =
      Bonfire.Classify.Categories.list_tree(
        [:default, parent_category: group.id, type: :topic, tree_max_depth: 1],
        current_user: user,
        pagination: %{limit: 50}
      )

    assert [beyond] = Enum.map(topics, &id/1) -- Enum.map(loaded, &id/1)

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      composer |> element("[data-audience-group='#{group.id}']") |> render_click()
      composer |> element("[data-group-audience=moderators]") |> render_click()
      composer |> element("[data-audience-topic='#{beyond}']") |> render_click()

      assert has_element?(composer, "input[name=context_id][value='#{beyond}']")
      assert has_element?(composer, "input[name='to_boundaries[]'][value=moderators]")
      render(view)
    end)
  end

  test "a group joined or left since the last opening is up to date at the next one" do
    account = fake_account!()
    user = fake_user!(account)
    attrs = %{membership: "open", visibility: "global", participation: "anyone"}

    [left, joined] =
      for name <- ["Left collective", "Joined collective"],
          do: Bonfire.Classify.Simulate.fake_group!(fake_user!(), Map.put(attrs, :name, name))

    {:ok, _} = Bonfire.Classify.Categories.join_group(user, left)

    conn(user: user, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_audience_picker")
      assert has_element?(composer, "[data-audience-group='#{left.id}']")
      refute has_element?(composer, "[data-audience-group='#{joined.id}']")

      {:ok, _} = Bonfire.Classify.Categories.join_group(user, joined)
      Bonfire.Classify.Categories.leave_group(user, left)

      open_menu(composer, "composer_audience_picker")
      refute has_element?(composer, "[data-audience-group='#{left.id}']")
      assert has_element?(composer, "[data-audience-group='#{joined.id}']")
      render(view)
    end)
  end
end
