defmodule Bonfire.UI.Groups.NewGroupLive do
  use Bonfire.UI.Common.Web, :stateful_component

  prop parent, :any, default: nil
  prop parent_id, :any, default: nil
  prop open_btn_wrapper_class, :css_class, default: "flex flex-1 w-full"
  prop open_btn_class, :css_class, default: "flex items-center gap-2 text-sm text-muted"

  prop header_action, :boolean, default: false

  @doc "With `header_action`, shows only the plus"
  prop compact, :boolean, default: false

  slot open_btn
end
