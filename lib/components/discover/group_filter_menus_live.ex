defmodule Bonfire.UI.Groups.GroupFilterMenusLive do
  @moduledoc "The filter menu of the /groups directory, with the links to the Joined and Archived pages."
  use Bonfire.UI.Common.Web, :stateless_component

  @doc "From `Bonfire.UI.Groups.GroupFiltersLive.menus/1`"
  prop menus, :list, default: []
  @doc "The /groups filters form"
  prop form, :any, required: true
  @doc "The page showing, whose own link is left out"
  prop view, :atom, default: :discover

  @doc "True when any group of options isn't at its default."
  def filtered?(menus),
    do: Enum.any?(menus, fn {_, _, _, value, default, _} -> value != default end)

  @doc "The other directory pages, as `{view, label}`."
  def pages(view) do
    [{:joined, l("Joined groups")}, {:archived, l("Archived groups")}]
    |> Enum.reject(fn {page, _} -> page == view end)
  end
end
