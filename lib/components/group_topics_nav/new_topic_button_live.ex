defmodule Bonfire.UI.Groups.NewTopicButtonLive do
  @moduledoc "The New topic button, which opens the topic form. It ends the topics' row (`Bonfire.UI.Groups.GroupTopicsNavLive`), or is on the header's member line while there are no topics (`Bonfire.UI.Groups.GroupHeroLive`): in one place or the other, never both, so it keeps one id."
  use Bonfire.UI.Common.Web, :stateless_component

  prop group, :any, required: true

  @doc "Extra classes for the button itself."
  prop class, :css_class, default: nil
end
