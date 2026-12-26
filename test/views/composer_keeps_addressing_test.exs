defmodule Bonfire.UI.Groups.ComposerKeepsAddressingTest do
  @moduledoc """
  Who a draft is for (reply target, group or topic, audience) must survive a dropped connection and a minimise: otherwise text written for a few people is published to everyone.

  A reconnect starts a new composer process with defaults, and the browser then sends it the form it still holds. `reconnect/3` does the same: it reads the old form's fields, mounts the page again, and sends them to the new form.
  """
  use Bonfire.UI.Groups.ConnCase, async: false
  @moduletag :ui
  require Ecto.Query

  @text "text typed before the connection dropped"

  setup do
    account = fake_account!()
    me = fake_user!(account)

    group =
      Bonfire.Classify.Simulate.fake_group!(me, %{
        name: "Kept audience",
        visibility: "members:private",
        default_content_visibility: "members:private"
      })

    {:ok, conn: conn(user: me, account: account), me: me, group: group}
  end

  describe "after a reconnect" do
    test "a reply is still a reply to the same post", %{conn: conn, me: me, group: group} do
      post = Bonfire.Classify.Simulate.fake_post_in_group!(me, group, "<p>original post</p>")
      path = "/discussion/#{id(post)}"

      composer = open_reply(conn, path, post)

      before = addressing(composer.view)
      assert before["reply_to"]["reply_to_id"] == id(post)

      assert addressing(reconnect(conn, path, composer.view)) == before
    end

    test "a post on my profile keeps the narrower audience I chose", %{conn: conn} do
      composer = open_page(conn, "/feed/local")
      open_menu(composer.view, "composer_visibility_picker")
      composer.view |> element("[data-audience-preset=local]") |> render_click()

      before = addressing(composer.view)
      assert before["to_boundaries"] == ["local"]

      assert addressing(reconnect(conn, "/feed/local", composer.view)) == before
    end

    test "a post in a topic keeps the topic and the audience I chose", %{
      conn: conn,
      me: me,
      group: group
    } do
      topic =
        Bonfire.Classify.Simulate.fake_category!(me, group, %{type: :topic, name: "Kept topic"})

      composer = open_page(conn, "/feed/local")
      open_menu(composer.view, "composer_audience_picker")
      composer.view |> element("[data-audience-group='#{group.id}']") |> render_click()
      composer.view |> element("[data-audience-topic='#{topic.id}']") |> render_click()
      composer.view |> element("[data-group-audience=moderators]") |> render_click()

      before = addressing(composer.view)
      assert before["context_id"] == topic.id
      assert before["to_boundaries"] == ["moderators"]

      assert addressing(reconnect(conn, "/feed/local", composer.view)) == before
    end

    test "a reply keeps the narrower audience I chose", %{conn: conn} do
      post = public_post(fake_user!())
      path = "/post/#{id(post)}"
      composer = open_reply(conn, path, post)

      composer.view
      |> element("[data-reply-audience=reply_participants]")
      |> render_click()

      before = addressing(composer.view)
      assert before["to_boundaries"] == ["reply_participants"]

      assert addressing(reconnect(conn, path, composer.view)) == before
    end

    test "a post in a group keeps the group's default audience", %{conn: conn, group: group} do
      path = "/&#{group.character.username}"
      composer = open_page(conn, path)
      composer.page |> element("#inline_composer_placeholder_open") |> render_click()

      before = addressing(composer.view)
      assert before["context_id"] == group.id
      assert before["to_boundaries"] == ["members:private"]

      assert addressing(reconnect(conn, path, composer.view)) == before
    end

    test "a post with a content warning still has it, and is still marked sensitive", %{
      conn: conn
    } do
      composer = open_page(conn, "/feed/local")
      composer.view |> element("#sensitive_btn button") |> render_click()
      assert form_params(composer.view)["sensitive"] == "true"

      assert_content_warning_on(reconnect(conn, "/feed/local", composer.view))
    end

    test "a reply keeps the content warning it took from the post, unless I removed it", %{
      conn: conn
    } do
      {:ok, post} =
        Bonfire.Posts.publish(
          current_user: fake_user!(),
          post_attrs: %{post_content: %{html_body: "original post", summary: "spoiler"}},
          boundary: "public"
        )

      path = "/post/#{id(post)}"
      composer = open_reply(conn, path, post)
      refute has_element?(composer.view, "#smart_input_summary.hidden")
      held = form_params(composer.view)

      kept = put_in(held, ["post", Access.key("post_content", %{})], %{"summary" => "spoiler"})
      refute has_element?(send_recovery(conn, path, kept), "#smart_input_summary.hidden")

      removed = put_in(held, ["post", Access.key("post_content", %{})], %{"summary" => ""})
      removed = Map.put(removed, "sensitive", "false")
      assert has_element?(send_recovery(conn, path, removed), "#smart_input_summary.hidden")
    end

    test "a quote still quotes the same post", %{conn: conn, me: me} do
      post = public_post(me)
      composer = open_page(conn, "/post/#{id(post)}")

      composer.page
      |> element("[phx-click='Bonfire.Social.Boosts:quote'][phx-value-id='#{id(post)}']")
      |> render_click()

      before = form_params(composer.view)
      assert before["smart_input_opts"]["quoted_object"] == id(post)

      composer = reconnect(conn, "/feed/local", composer.view)
      recovered = form_params(composer)
      assert recovered["quoted_url"] == before["quoted_url"]
      assert recovered["smart_input_opts"]["quoted_object"] == id(post)

      # the recovery fields are part of the form that publishes
      submit_text(composer)
      assert published?()
    end

    test "a private message is still a message to the same person", %{conn: conn} do
      friend = fake_user!()
      composer = open_page(conn, "/messages")

      start_message(composer.page, friend)

      before = form_params(composer.view)
      assert before["create_object_type"] == "message"
      assert Map.keys(before["to_circles"]) == [id(friend)]

      # another page: this one would open the message by itself
      recovered = form_params(reconnect(conn, "/feed/local", composer.view))
      assert recovered["create_object_type"] == "message"
      assert recovered["to_circles"] == before["to_circles"]
      assert recovered["to_boundaries"] == before["to_boundaries"]
    end

    test "the composer is open again only if it was open", %{conn: conn, me: me} do
      post = public_post(me)
      path = "/post/#{id(post)}"

      composer = open_reply(conn, path, post)

      assert form_params(reconnect(conn, path, composer.view))["smart_input_opts"]["open"] ==
               "true"

      composer.view |> element("#minimize_composer_button") |> render_click()

      assert form_params(reconnect(conn, path, composer.view))["smart_input_opts"]["open"] ==
               "false"
    end

    test "a reply to a post deleted meanwhile can't be posted until I choose who it's for", %{
      conn: conn,
      me: me
    } do
      post = public_post(me)
      composer = open_reply(conn, "/post/#{id(post)}", post)
      {:ok, _} = Bonfire.Social.Objects.delete(post, current_user: me)

      recovered = reconnect(conn, "/feed/local", composer.view)

      assert addressing(recovered)["to_boundaries"] == ["not_chosen"]
      assert has_element?(recovered, "#submit_btn[disabled]")
      assert has_element?(recovered, "#composer_visibility_picker", "Choose who can see this")

      open_menu(recovered, "composer_visibility_picker")
      recovered |> element("[data-audience-preset=local]") |> render_click()

      assert addressing(recovered)["to_boundaries"] == ["local"]
      assert has_element?(recovered, "#submit_btn:not([disabled])")
    end

    # the editor's script can turn Post on, so the server must refuse as well
    test "a post whose audience was lost is refused, and its text kept", %{conn: conn, me: me} do
      post = public_post(me)
      composer = open_reply(conn, "/post/#{id(post)}", post)
      {:ok, _} = Bonfire.Social.Objects.delete(post, current_user: me)
      recovered = reconnect(conn, "/feed/local", composer.view)

      submit_text(recovered)

      refute published?()
      assert addressing(recovered)["to_boundaries"] == ["not_chosen"]
      assert has_element?(recovered, "#submit_btn[data-audience-not-chosen]")
    end

    test "a group's own default is kept, even one that publishing narrows", %{conn: conn, me: me} do
      group =
        Bonfire.Classify.Simulate.fake_group!(me, %{
          name: "Not federated",
          visibility: "nonfederated",
          default_content_visibility: "public"
        })

      refute "public" in Bonfire.Classify.Boundaries.list_post_audiences(group)

      assert_group_draft_kept(conn, group, ["public"])
    end

    test "a group with no default of its own keeps the draft too", %{conn: conn, me: me} do
      group = Bonfire.Classify.Simulate.fake_group!(me, %{name: "No default"})

      {:ok, _} =
        Bonfire.Common.Settings.put([:default_content_visibility], nil,
          scope: group,
          current_user: me
        )

      # its form names no audience: publishing works it out
      assert_group_draft_kept(conn, group, nil)
    end

    test "a post on my profile isn't mixed with the message the page opens", %{conn: conn} do
      friend = fake_user!()
      composer = open_page(conn, "/feed/local")
      open_menu(composer.view, "composer_visibility_picker")
      composer.view |> element("[data-audience-preset=local]") |> render_click()
      before = addressing(composer.view)

      reopened = open_page(conn, "/messages")
      start_message(reopened.page, friend)
      assert form_params(reopened.view)["create_object_type"] == "message"

      push_recovery(reopened.view, form_params(composer.view))

      assert addressing(reopened.view) == before
      assert form_params(reopened.view)["create_object_type"] in [nil, ""]
    end

    test "an audience I can't choose is not accepted", %{conn: conn} do
      composer = open_page(conn, "/feed/local")

      recovered =
        send_recovery(
          conn,
          "/feed/local",
          composer.view |> form_params() |> Map.put("to_boundaries", [Needle.ULID.generate()])
        )

      assert addressing(recovered)["to_boundaries"] == ["not_chosen"]
      assert has_element?(recovered, "#submit_btn[disabled]")
    end
  end

  test "minimising and reopening in a group keeps the audience I chose", %{
    conn: conn,
    group: group
  } do
    conn
    |> visit("/&#{group.character.username}")
    |> wait_async()
    |> click_button("#inline_composer_placeholder_open", "Start a discussion…")
    |> PhoenixTest.unwrap(fn view ->
      composer = composer_view(view)
      composer |> element("[data-group-audience=moderators]") |> render_click()

      before = audience(composer)
      assert before["to_boundaries"] == ["moderators"]

      composer |> element("#minimize_composer_button") |> render_click()
      assert audience(composer) == before

      # what the Compose button pushes to reopen it
      render_click(composer, "Bonfire.UI.Common.SmartInput:select_smart_input", %{
        "opts" => Jason.encode!(%{open: true}),
        "merge_opts" => true
      })

      assert audience(composer) == before

      # the page's own button sends the group's default audience again
      press_start_discussion(view, composer)
      assert audience(composer) == before

      render(view)
    end)
  end

  test "after posting in a group, the next post starts with the group's default audience", %{
    conn: conn,
    group: group
  } do
    composer = open_page(conn, "/&#{group.character.username}")
    press_start_discussion(composer.page, composer.view)
    composer.view |> element("[data-group-audience=moderators]") |> render_click()
    assert audience(composer.view)["to_boundaries"] == ["moderators"]

    submit_text(composer.view)
    live_async_wait(composer.page)
    press_start_discussion(composer.page, composer.view)
    assert audience(composer.view)["to_boundaries"] == ["members:private"]
  end

  test "choosing a group audience leaves the content warning I typed alone", %{
    conn: conn,
    group: group
  } do
    composer = open_page(conn, "/&#{group.character.username}")
    press_start_discussion(composer.page, composer.view)
    submit_text(composer.view)
    live_async_wait(composer.page)
    press_start_discussion(composer.page, composer.view)
    render(composer.view)
    forget_push_events()

    composer.view |> element("[data-group-audience=moderators]") |> render_click()
    assert audience(composer.view)["to_boundaries"] == ["moderators"]

    refute_push_event(composer.view, "smart_input:clear_cw", %{})
  end

  # the ones pushed before the step under test
  defp forget_push_events do
    receive do
      {_ref, {:push_event, _name, _payload}} -> forget_push_events()
    after
      0 -> :ok
    end
  end

  defp submit_text(composer) do
    composer
    |> element("#smart_input_form")
    |> render_submit(%{"post" => %{"post_content" => %{"html_body" => @text}}})
  end

  defp published? do
    Bonfire.Common.Repo.exists?(
      Ecto.Query.from(pc in Bonfire.Data.Social.PostContent,
        where: ilike(pc.html_body, ^"%#{@text}%")
      )
    )
  end

  defp assert_group_draft_kept(conn, group, audience) do
    composer = open_page(conn, "/&#{group.character.username}")
    press_start_discussion(composer.page, composer.view)
    before = addressing(composer.view)
    assert before["context_id"] == group.id
    assert before["to_boundaries"] == audience

    assert addressing(reconnect(conn, "/&#{group.character.username}", composer.view)) == before
  end

  # its `phx-target` is the composer, in another LiveView: a browser finds it there, LiveViewTest would send the event to the page
  defp press_start_discussion(view, composer) do
    [button] =
      view
      |> render()
      |> Floki.parse_document!()
      |> Floki.find("#inline_composer_placeholder_open[phx-target='#smart_input']")

    [js] = Floki.attribute(button, "phx-click")

    ["push", %{"event" => event, "value" => value}] =
      js |> Jason.decode!() |> Enum.find(&match?(["push", _], &1))

    composer |> with_target("#smart_input") |> render_click(event, value)
  end

  defp open_page(conn, path) do
    {:ok, page, _html} = live(conn, path)
    live_async_wait(page)
    composer = composer_view(page)
    # a page opens its composer by messaging it: rendering both makes sure that was handled
    render(page)
    render(composer)
    %{page: page, view: composer}
  end

  defp open_reply(conn, path, post) do
    composer = open_page(conn, path)

    composer.page
    |> element("[data-id=action_reply][phx-value-id='#{id(post)}']")
    |> render_click()

    render(composer.view)
    composer
  end

  defp start_message(page, friend) do
    render_hook(page, "Bonfire.Messages:toggle_contact_picker", %{})

    render_hook(page, "Bonfire.Messages:toggle_recipient", %{
      "id" => id(friend),
      "name" => friend.profile.name
    })

    render_hook(page, "Bonfire.Messages:start_direct_message", %{})
  end

  defp public_post(me) do
    {:ok, post} =
      Bonfire.Posts.publish(
        current_user: me,
        post_attrs: %{post_content: %{html_body: "original post"}},
        boundary: "public"
      )

    post
  end

  defp reconnect(conn, path, old_composer),
    do: send_recovery(conn, path, form_params(old_composer))

  defp send_recovery(conn, path, held_by_browser) do
    %{view: composer} = open_page(conn, path)
    push_recovery(composer, held_by_browser)
  end

  defp push_recovery(composer, held_by_browser) do
    params =
      held_by_browser
      |> put_in(["post", Access.key("post_content", %{}), "html_body"], @text)
      |> Map.put("_target", ["post", "post_content", "html_body"])

    # as LiveView's `pushFormRecovery` does: the new form's recovery event, else its change event
    [form] = composer |> render() |> Floki.parse_document!() |> Floki.find("#smart_input_form")
    [event | _] = Floki.attribute(form, "phx-auto-recover") ++ Floki.attribute(form, "phx-change")
    [target] = Floki.attribute(form, "phx-target")

    composer |> with_target(target) |> render_change(event, params)
    composer
  end

  defp assert_content_warning_on(composer) do
    assert form_params(composer)["sensitive"] == "true"
    refute has_element?(composer, "#smart_input_summary.hidden")
  end

  # without `mentions`: the group's own tag, which only notifies, comes and goes as the host view renders
  defp audience(composer), do: composer |> addressing() |> Map.delete("mentions")

  defp addressing(composer) do
    composer
    |> form_params()
    |> Map.take(["reply_to", "context_id", "to_boundaries", "to_circles", "mentions"])
  end

  # the fields a browser would send for the composer's form
  defp form_params(composer) do
    # twice: a choice reaches the composer through a message its process sends itself
    render(composer)

    composer
    |> render()
    |> Floki.parse_document!()
    |> Floki.find("#smart_input_form input[name]")
    |> Enum.reject(&(unchecked?(&1) or Floki.attribute(&1, "type") == ["file"]))
    |> Enum.map_join("&", fn input ->
      [name] = Floki.attribute(input, "name")
      value = input |> Floki.attribute("value") |> List.first() || ""
      URI.encode_www_form(name) <> "=" <> URI.encode_www_form(value)
    end)
    |> Plug.Conn.Query.decode()
    |> Map.put_new("post", %{})
  end

  defp unchecked?(input),
    do:
      Floki.attribute(input, "type") in [["checkbox"], ["radio"]] and
        Floki.attribute(input, "checked") == []
end
