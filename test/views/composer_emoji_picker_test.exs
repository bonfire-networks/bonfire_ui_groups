defmodule Bonfire.UI.Groups.ComposerEmojiPickerTest do
  use Bonfire.UI.Groups.ConnCase, async: false
  @moduletag :ui

  setup do
    account = fake_account!()
    me = fake_user!(account)
    {:ok, account: account, me: me}
  end

  test "the composer has the shared emoji picker, with the emoji list from our own server",
       %{account: account, me: me} do
    conn(user: me, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      assert has_element?(
               composer,
               "#emoji_picker_in_composer[data-sheet-on-mobile=true][data-top-layer=true]"
             )

      assert has_element?(
               composer,
               "#emoji_picker_in_composer_trigger[aria-label='Insert emoji'][aria-expanded=false]"
             )

      assert has_element?(
               composer,
               "#emoji_picker_in_composer_picker[data-emoji-list^='/assets/emoji/'][data-picker-bundle^='/assets/emoji_panel']"
             )

      render(view)
    end)
  end

  test "an emoji added after the page was opened is there the next time the picker asks", %{
    account: account,
    me: me
  } do
    conn(user: me, account: account)
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      picker = element(composer, "#emoji_picker_in_composer_picker")

      render_hook(picker, "Bonfire.UI.Common.SmartInput:custom_emojis", %{})
      assert_reply(composer, %{custom_emojis: []})

      {:ok, _} =
        Bonfire.Files.EmojiUploader.add_emoji(
          me,
          Bonfire.Files.Simulation.icon_file(),
          "Campfire",
          "campfire"
        )

      render_hook(picker, "Bonfire.UI.Common.SmartInput:custom_emojis", %{})

      assert_reply(composer, %{custom_emojis: [%{name: "Campfire", shortcode: ":campfire:"}]})
      render(view)
    end)
  end
end
