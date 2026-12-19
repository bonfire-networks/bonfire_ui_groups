defmodule Bonfire.UI.Groups.GroupFiltersLive do
  use Bonfire.UI.Common.Web, :stateless_component

  @doc "`:discover`, `:joined` or `:archived`"
  prop view, :atom, default: :discover
  prop search_term, :string, default: ""
  prop join_filter, :string, default: "all"
  prop origin, :string, default: "all"

  @doc "True while the search index answers the typed term, when the public/private switch takes the joining-policy menu's place"
  prop index_search, :boolean, default: false
  prop search_index, :string, default: "public"

  @doc "Builds the directory's search, origin and policy form."
  def render(assigns) do
    form =
      to_form(
        %{
          "search_term" => assigns.search_term,
          "join_filter" => assigns.join_filter,
          "origin" => assigns.origin,
          "index" => assigns.search_index
        },
        as: :group_filters
      )

    assigns
    |> assign(:form, form)
    |> render_sface()
  end

  def origins,
    do: [
      {"all", l("All instances")},
      {"local", l("This instance")},
      {"remote", l("Other instances")}
    ]

  def join_policies,
    do: [
      {"all", l("Any joining policy")},
      {"open", l("Open to join")},
      {"request", l("By request")},
      {"invite", l("Invite only")}
    ]

  @doc "The search indexes a search on /groups can read, as the search page's switch names them."
  def search_indexes,
    do: [
      {"public", l("Public only")},
      {"closed", l("Private only")}
    ]

  @doc "The filter menu's options. While the index answers a typed term, public/private takes the joining policy's place."
  def menus(assigns) do
    [
      {:origin, "group-origin-filters", origins(), assigns.origin, "all", l("Hosted on")},
      if assigns.index_search do
        {:index, "group-index-filters", search_indexes(), assigns.search_index, "public",
         l("Search in")}
      else
        {:join_filter, "group-policy-filters", join_policies(), assigns.join_filter, "all",
         l("Joining")}
      end
    ]
  end

  @doc "The filters set, as `{field, label, path without it}`. Public/private isn't in the URL, so it's left out."
  def active_filters(%{view: view} = assigns) do
    query = %{
      "search_term" => assigns.search_term,
      "origin" => assigns.origin,
      "join_filter" => assigns.join_filter
    }

    for {field, _id, options, value, default, _legend} <- menus(assigns),
        field != :index and value != default do
      {field, selected_label(options, value),
       Bonfire.UI.Groups.ExploreLive.view_path(view, Map.delete(query, to_string(field)))}
    end
  end

  @doc "The label of the selected option."
  def selected_label(options, value),
    do: Enum.find_value(options, elem(hd(options), 1), fn {v, label} -> v == value && label end)
end
