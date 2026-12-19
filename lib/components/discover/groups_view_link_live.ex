defmodule Bonfire.UI.Groups.GroupsViewLinkLive do
  @moduledoc "The button from the /groups home view to the other one."
  use Bonfire.UI.Common.Web, :stateless_component

  prop to, :string, required: true
  @doc "`:directory` or `:updates`"
  prop other, :atom, required: true
end
