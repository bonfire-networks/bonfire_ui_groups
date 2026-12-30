defmodule Bonfire.UI.Groups.WidgetGroupLive do
  @moduledoc """
  The group's reference card in the right rail (the drawer on a phone): About (the group's description on wide screens, access details, creation date, parent group), Rules and Moderators. Everything it shows is loaded by the page, so it runs no queries.
  """
  use Bonfire.UI.Common.Web, :stateless_component

  prop group, :any, required: true

  @doc "The group this one is part of, for nested groups."
  prop parent, :any, default: nil

  prop moderators, :list, default: []

  @doc "The group's own display-ready rules sections, without the instance rules it shares, see `Bonfire.CommunityRules.get_entity_rules_sections/2`. Never `nil`: `any_rules?(nil)` reads the instance's rules instead."
  prop rules_sections, :list, default: []

  @doc "The instance's display-ready rules sections, shown in a closed fold under the group's own."
  prop instance_rules_sections, :list, default: []

  prop membership_slug, :string, default: nil
  prop visibility_slug, :string, default: nil
  prop participation_slug, :string, default: nil
  prop content_visibility_slug, :string, default: nil

  @doc "When the group was created, already formatted."
  prop created, :string, default: nil

  @doc "The page's tab: the members tab lists the moderators itself."
  prop selected_tab, :any, default: nil

  def render(assigns) do
    assigns
    |> assign(
      :preset,
      %{
        membership: assigns.membership_slug,
        visibility: assigns.visibility_slug,
        participation: assigns.participation_slug
      }
      |> Bonfire.Boundaries.Presets.preset_slug_from_dims()
      |> Bonfire.Boundaries.Presets.group_preset_meta()
    )
    |> assign(
      :access_rows,
      access_rows(
        assigns.membership_slug,
        assigns.visibility_slug,
        assigns.participation_slug,
        assigns.content_visibility_slug
      )
    )
    |> render_sface()
  end

  @doc """
  The access dimensions, in reading order, for the "Who can" list: each with its slug, the row's label and the preset's metadata. A dimension whose slug has no preset is left out.

      iex> Bonfire.UI.Groups.WidgetGroupLive.access_rows("open", "global", "group_members", "public") |> Enum.map(&elem(&1, 0))
      [:visibility, :membership, :participation, :default_content_visibility]
      iex> Bonfire.UI.Groups.WidgetGroupLive.access_rows("open", nil, nil, nil) |> Enum.map(&elem(&1, 0))
      [:membership]
  """
  def access_rows(membership_slug, visibility_slug, participation_slug, content_visibility_slug) do
    [
      # who can see the group comes before who can join it
      {:visibility, visibility_slug, l("Find group")},
      # the labels are verbs ("who can join / post"), so they use the shared verb entries, which translate apart from the nouns ("a post")
      # {:membership, membership_slug, l("Join")},
      # {:participation, participation_slug, l("Post")},
      {:membership, membership_slug, lc("verb: action", "Join", [], :bonfire_classify)},
      {:participation, participation_slug, lc("verb: action", "Post", [], :bonfire_posts)},
      {:default_content_visibility, content_visibility_slug, l("See content")}
    ]
    |> Enum.flat_map(fn {dimension, slug, label} ->
      case Bonfire.Boundaries.Presets.dimension_meta(dimension, slug) do
        %{} = meta -> [{dimension, slug, label, meta}]
        _ -> []
      end
    end)
  end
end
