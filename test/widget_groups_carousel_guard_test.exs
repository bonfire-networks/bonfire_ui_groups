defmodule Bonfire.UI.Groups.WidgetGroupsCarouselGuardTest do
  # widgets render inside the page's process, so a load that failed (eg. a query that timed out) gives a value the template renders as "nothing", not a crash. The cache keeps the failure for a few minutes (see `Bonfire.Common.CacheTest`, "with guard: true"); this checks what the loader gives meanwhile
  use ExUnit.Case, async: false

  alias Bonfire.Common.Cache
  alias Bonfire.UI.Groups.WidgetGroupsCarouselLive

  test "while a failed load is kept in the cache, guests see no groups" do
    key = "widget_groups_carousel_guard:#{System.unique_integer([:positive])}"
    on_exit(fn -> Cache.remove(key) end)
    Cache.put(key, {:error, %RuntimeError{message: "the query timed out"}}, async: false)

    assert WidgetGroupsCarouselLive.list_guest_groups(cache_key: key) == {[], %{}}
  end
end
