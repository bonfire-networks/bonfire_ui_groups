defmodule Bonfire.UI.Groups.QuietComposerTest do
  use Bonfire.UI.Groups.ConnCase, async: false
  @moduletag :ui

  setup do
    account = fake_account!()
    user = fake_user!(account)
    {:ok, conn: conn(user: user, account: account)}
  end

  test "personal posts keep type and audience in the header and publishing tools in the footer",
       %{conn: conn} do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      assert has_element?(composer, "#composer_audience_picker_trigger", "Your profile")
      assert has_element?(composer, "#composer_visibility_picker_trigger", "Public")
      refute has_element?(composer, "#composer_audience_picker [data-audience-preset]")

      assert has_element?(
               composer,
               "#composer_resize_handle[role=separator][tabindex='0'][aria-label='Resize composer']"
             )

      # a note is the base: the type menu shows the note, first and current, in the header and the phone bar
      assert has_element?(composer, "#composer_type_menu_trigger[aria-label='Post type: Post']")
      # phones: the title is the menu, so there is no title next to it
      assert has_element?(
               composer,
               "#bar_composer_type_menu_trigger[aria-label='Post type: Post']",
               "Post"
             )

      assert has_element?(
               composer,
               "#composer_type_menu_panel li:first-child button[aria-current=true]"
             )

      # the optional title is only offered when posting in a group/topic
      refute has_element?(composer, "#smart_input_post_title")
      refute has_element?(composer, "#title_btn")
      assert has_element?(composer, "#composer_publish_controls #language_dropdown")
      # closing lives in the header; an empty composer closes without asking
      assert has_element?(composer, "header #composer_close #close_composer_button")
      refute has_element?(composer, "#smart_input_more_options #discard_composer")
      refute has_element?(composer, "#composer_publish_controls #composer_type_menu")
      assert has_element?(composer, "#composer_header_actions > #composer_author:first-child")
      assert has_element?(composer, "#expand_composer_button[aria-label='Expand composer']")

      assert has_element?(
               composer,
               "#minimize_composer_button[aria-label='Minimise composer, keep draft']"
             )

      render(view)
    end)
  end

  test "policy controls are a labelled group that includes the custom boundaries editor", %{
    conn: conn
  } do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      assert has_element?(
               composer,
               "#composer_policy_controls[role=group][aria-label='Audience and permissions'] #composer_audience_picker"
             )

      assert has_element?(
               composer,
               "#composer_policy_controls #define_permissions button[aria-label='Custom boundaries']"
             )

      render(view)
    end)
  end

  test "personal audience and permission panels reuse and retain the boundary editor state", %{
    conn: conn
  } do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      composer |> element("#define_permissions button[data-role=open_modal]") |> render_click()
      assert has_element?(composer, "#customize_boundary_live [data-role=action_toggle_reply]")
      assert has_element?(composer, "[data-role=permissions_audience_summary]", "Public")

      assert has_element?(
               composer,
               "[data-role=permission_interactions] [data-role=action_toggle_reply]"
             )

      assert has_element?(
               composer,
               "[data-role=permission_interactions] [data-role=action_toggle_quote]"
             )

      assert has_element?(
               composer,
               "[data-role=permission_reading] [data-role=action_toggle_read]"
             )

      refute has_element?(composer, "#customize_boundary_live_general_access_list")
      assert has_element?(composer, "#customize_boundary_live [data-role=save_boundary]", "Done")

      composer
      |> element("#customize_boundary_live [data-role=action_toggle_reply]")
      |> render_click()

      refute has_element?(
               composer,
               "#customize_boundary_live [data-role=action_toggle_reply][checked]"
             )

      assert has_element?(composer, "[data-role=action_exceptions_reply]", "Allow exceptions")
      composer |> element("#customize_boundary_live [data-role=save_boundary]") |> render_click()
      open_menu(composer, "composer_visibility_picker")
      assert has_element?(composer, "[data-audience-preset=public]")
      composer |> element("#define_permissions button[data-role=open_modal]") |> render_click()
      assert has_element?(composer, "#customize_boundary_live [data-role=action_toggle_reply]")

      refute has_element?(
               composer,
               "#customize_boundary_live [data-role=action_toggle_reply][checked]"
             )

      composer
      |> element("#customize_boundary_live [data-role=action_toggle_read]")
      |> render_click()

      assert has_element?(composer, "#composer_visibility_picker_trigger", "Custom audience")
      render(view)
    end)
  end

  test "direct messages get the encryption notice instead of audience controls", %{conn: conn} do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      assert has_element?(composer, "#composer_visibility_picker")

      # how the messages page opens its composer (`open_dm_composer/2`)
      render_click(composer, "Bonfire.UI.Common.SmartInput:select_smart_input", %{
        "opts" => Jason.encode!(%{create_object_type: "message"})
      })

      assert has_element?(composer, "#composer_policy_controls", "Not encrypted")
      refute has_element?(composer, "#composer_audience_picker")
      refute has_element?(composer, "#composer_visibility_picker")
      refute has_element?(composer, "#composer_group_visibility")
      refute has_element?(composer, "#composer_reply_visibility")
      refute has_element?(composer, "#define_permissions")
      render(view)
    end)
  end

  test "locked audience permissions explain why quick controls are unavailable", %{conn: conn} do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      open_menu(composer, "composer_visibility_picker")
      composer |> element("[data-audience-preset=mentions]") |> render_click()
      composer |> element("#define_permissions button[data-role=open_modal]") |> render_click()

      assert has_element?(
               composer,
               "[data-role=permissions_locked_notice]",
               "This audience controls access through its recipients"
             )

      for action <- ~w(read reply quote) do
        assert has_element?(composer, "[data-role=action_toggle_#{action}][disabled]")
      end

      assert has_element?(composer, "[data-role=toggle_advanced_permissions]")
      render(view)
    end)
  end

  test "messages retain the encryption notice and Send without type or scheduling controls", %{
    conn: conn
  } do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_smart_input", %{
        "opts" => Jason.encode!(%{create_object_type: :message, open: true})
      })

      assert render(composer) =~ "Not encrypted"
      assert has_element?(composer, "#submit_btn", "Send")
      refute has_element?(composer, "#composer_type_menu")
      refute has_element?(composer, "#bar_composer_type_menu")
      refute has_element?(composer, "#scheduled_at_btn")
      assert has_element?(composer, "header #composer_close")
      render(view)
    end)
  end

  test "closing asks before discarding only when there is something to lose", %{conn: conn} do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      assert has_element?(composer, "header #composer_close #close_composer_button")
      refute has_element?(composer, "#discard_composer")

      open_menu(composer, "composer_visibility_picker")
      composer |> element("[data-audience-preset=local]") |> render_click()

      composer
      |> element("#smart_input_form")
      |> render_change(%{
        "_target" => ["post", "post_content", "html_body"],
        "post" => %{"post_content" => %{"html_body" => "A half-written thought"}}
      })

      assert has_element?(
               composer,
               "header #composer_close #discard_composer button[aria-label='Close and discard draft']"
             )

      refute has_element?(composer, "#close_composer_button")

      # the question offers to keep the draft, not only Discard
      composer
      |> element("header #composer_close #discard_composer button[data-role=open_modal]")
      |> render_click()

      composer |> element("#keep_draft", "Keep draft") |> render_click()

      assert has_element?(composer, "#persistent_modal.modal-closed")
      assert has_element?(composer, "input[name='smart_input_opts[open]'][value=false]")
      # still a draft: the text itself is in the browser's editor
      assert has_element?(composer, "header #composer_close #discard_composer")

      # reopened, it is still for who I chose
      composer |> element("#composer_draft_bar") |> render_click()
      assert has_element?(composer, "input[name='to_boundaries[]'][value=local]")
      render(view)
    end)
  end

  test "without a connection, a post says its text is kept once there is some", %{conn: conn} do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      # the browser shows it (composer_connection_live.hooks.js)
      line = "[role=status] [data-role=composer_connection][hidden]"

      assert has_element?(composer, line, "You are offline.")
      refute has_element?(composer, line, "Your text is kept.")

      composer
      |> element("#smart_input_form")
      |> render_change(%{"post" => %{"post_content" => %{"html_body" => "A draft"}}})

      assert has_element?(composer, line, "You are offline. Your text is kept.")
      render(view)
    end)
  end

  test "the type menus tick the current type", %{conn: conn} do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      for menu <- ["#composer_type_menu", "#bar_composer_type_menu"] do
        assert has_element?(
                 composer,
                 "#{menu} button[aria-current=true] [iconify='heroicons:check']"
               )

        refute has_element?(
                 composer,
                 "#{menu} button:not([aria-current]) [iconify='heroicons:check']"
               )
      end

      render(view)
    end)
  end

  test "on phones the title is plain text when there is only one type" do
    alias Bonfire.UI.Common.SmartInput.LiveHandler

    for type <- LiveHandler.tray_types(LiveHandler.active_smart_input_component(nil, nil)) do
      Process.put([Application.get_application(type), type, :modularity], :disabled)
      Bonfire.Common.Extend.clear_modularity_cache(type)
    end

    html =
      render_component(&Bonfire.UI.Common.ComposerTypeMenuLive.render/1, %{
        id_prefix: "bar_",
        as_title: true,
        smart_input_opts: %{},
        __context__: %{}
      })

    assert html =~ "Post"
    refute html =~ "bar_composer_type_menu"
  end

  test "the editor follows the post type when switched between article and post", %{conn: conn} do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      article_editor = "#editor_milkdown_container[data-object-type=article]"

      assert has_element?(composer, "#editor_milkdown_container")
      refute has_element?(composer, article_editor)

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_smart_input", %{
        "opts" => Jason.encode!(%{create_object_type: :article, open: true})
      })

      assert has_element?(composer, article_editor)

      composer |> element("#composer_type_menu_panel button", "Post") |> render_click()

      assert has_element?(composer, "#editor_milkdown_container")
      refute has_element?(composer, article_editor)
      render(view)
    end)
  end

  test "articles show only the title by default and offer the summary from the more menu", %{
    conn: conn
  } do
    conn
    |> visit("/feed/local")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)

      render_click(composer, "Bonfire.UI.Common.SmartInput:select_smart_input", %{
        "opts" => Jason.encode!(%{create_object_type: :article, open: true})
      })

      assert has_element?(composer, "#smart_input_post_title:not(.hidden) #composer_post_title")
      # outside a group the title stays optional
      assert has_element?(composer, "#composer_post_title[placeholder=Optional]")
      assert has_element?(composer, "[data-role=title_hint]", "Title (optional)")
      assert has_element?(composer, "#smart_input_summary.hidden")

      composer |> element("#summary_btn") |> render_click()

      refute has_element?(composer, "#smart_input_summary.hidden")
      assert has_element?(composer, "#smart_input_summary", "Summary")
      refute has_element?(composer, "#summary_btn")
      render(view)
    end)
  end
end
