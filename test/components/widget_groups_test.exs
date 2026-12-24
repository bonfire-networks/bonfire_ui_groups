defmodule Bonfire.UI.Groups.WidgetGroupsTest do
  @moduledoc "The Groups widget as guests get it, on the static render of the guest home."
  use Bonfire.UI.Groups.ConnCase, async: false

  alias Bonfire.UI.Groups.WidgetGroupsCarouselLive

  setup do
    # the loader is cached for hours: start every test from the current DB state
    WidgetGroupsCarouselLive.list_guest_groups(cache: :reset)
    :ok
  end

  test "shows the Explore cards in a carousel when its layout is set so" do
    Process.put(
      [:bonfire_ui_groups, Bonfire.UI.Groups.WidgetGroupsCarouselLive, :layout],
      "carousel"
    )

    creator = fake_user!(fake_account!())

    for name <- ["First carousel group", "Second carousel group"] do
      Bonfire.Classify.Simulate.fake_group!(creator, %{name: name, visibility: "global"})
    end

    WidgetGroupsCarouselLive.list_guest_groups(cache: :reset)

    conn()
    |> get_conn_render("/?cache=skip")
    |> assert_has("[data-widget-id=groups] [data-carousel-card]", text: "First carousel group")
    |> assert_has("[data-widget-id=groups] [data-carousel-scroll=next]")
    |> refute_has("[data-widget-id=groups] [data-id=groups-widget-rows]")
  end

  test "shows local groups guests can see, but not private or federated ones" do
    creator = fake_user!(fake_account!())

    visible =
      Bonfire.Classify.Simulate.fake_group!(creator, %{
        name: "Guest visible group",
        visibility: "global"
      })

    private =
      Bonfire.Classify.Simulate.fake_group!(creator, %{
        name: "Members only group",
        visibility: "members:private"
      })

    # a public group mirrored from another instance: its `Peered` row is what makes it remote
    federated =
      Bonfire.Classify.Simulate.fake_group!(creator, %{
        name: "Federated group",
        visibility: "global"
      })

    assert {:ok, _} =
             Bonfire.Federate.ActivityPub.Peered.save_canonical_uri(
               federated,
               "https://elsewhere.example/groups/federated"
             )

    WidgetGroupsCarouselLive.list_guest_groups(cache: :reset)

    conn()
    |> get_conn_render("/")
    |> assert_has("[data-widget-id=groups] [data-role=widget-heading]", text: "Groups")
    # a widget row, with the /groups row's join action
    |> assert_has("[data-widget-id=groups] article#group-preview-#{id(visible)}",
      text: "Guest visible group"
    )
    |> assert_has(
      "[data-widget-id=groups] #group-preview-#{id(visible)} a#group-preview-link-#{id(visible)}[href='/group/#{visible.character.username}']",
      text: "Guest visible group"
    )
    |> assert_has(
      "[data-widget-id=groups] #group-preview-#{id(visible)} [data-role=group-card-action]"
    )
    |> assert_has("[data-widget-id=groups] [data-role=group-row-widget]")
    |> refute_has("[data-widget-id=groups] #group-preview-#{id(private)}")
    |> refute_has("[data-widget-id=groups]", text: "Members only group")
    |> refute_has("[data-widget-id=groups] #group-preview-#{id(federated)}")
    |> refute_has("[data-widget-id=groups]", text: "Federated group")
    |> assert_has("[data-widget-id=groups] a[href='/groups'][aria-label='Browse all groups']",
      text: "View all"
    )
  end

  # rows, at most five, then "View all"
  test "the groups are at most five rows" do
    creator = fake_user!(fake_account!())

    for n <- 1..6 do
      Bonfire.Classify.Simulate.fake_group!(creator, %{
        name: "Guest group #{n}",
        membership: "open",
        visibility: "global"
      })
    end

    WidgetGroupsCarouselLive.list_guest_groups(cache: :reset)

    conn()
    |> get_conn_render("/")
    |> assert_has("[data-widget-id=groups] [data-role=group-row-widget]", count: 5)
  end

  test "a group whose member list is open shows its first members' faces" do
    creator = fake_user!(fake_account!())
    member = fake_user!(fake_account!())

    group =
      Bonfire.Classify.Simulate.fake_group!(creator, %{
        name: "Open faces group",
        membership: "open",
        visibility: "global"
      })

    {:ok, _} = Bonfire.Classify.Categories.join_and_follow_group(member, group)

    WidgetGroupsCarouselLive.list_guest_groups(cache: :reset)

    conn()
    |> get_conn_render("/")
    |> assert_has(
      "#group-preview-#{id(group)} [data-role=group-row-faces] [title=\"#{member.profile.name}\"]"
    )
  end

  test "a group whose member list is private shows its moderators' faces, not its members'" do
    creator = fake_user!(fake_account!())
    member = fake_user!(fake_account!())

    group =
      Bonfire.Classify.Simulate.fake_group!(creator, %{
        name: "Private list faces group",
        membership: "on_request",
        visibility: "global"
      })

    {:ok, circle} = Bonfire.Classify.Categories.members_circle(group)
    Bonfire.Boundaries.Circles.add_to_circles(member, circle)

    WidgetGroupsCarouselLive.list_guest_groups(cache: :reset)

    conn()
    |> get_conn_render("/")
    |> assert_has(
      "#group-preview-#{id(group)} [data-role=group-row-faces] [title=\"#{creator.profile.name}\"]"
    )
    |> refute_has(
      "#group-preview-#{id(group)} [data-role=group-row-faces] [title=\"#{member.profile.name}\"]"
    )
  end
end
