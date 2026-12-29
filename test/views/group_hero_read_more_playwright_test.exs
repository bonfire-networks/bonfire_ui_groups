defmodule Bonfire.UI.Groups.GroupHeroReadMorePlaywrightTest do
  @moduledoc "The same tests as `Bonfire.UI.Groups.GroupHeroReadMoreBrowserTest`, with PhoenixTest in a real browser instead of Wallaby. Run with `just test-ui-browser`, HOSTNAME=localhost and matching SERVER_PORT/PUBLIC_PORT values, after installing the browser once with `just test-ui-browser-install`."
  use PhoenixTest.Playwright.Case,
    async: false,
    viewport: %{width: 1440, height: 1000},
    trace: :retain_on_failure

  @moduletag :ui
  @moduletag :browser
  @moduletag :playwright
  if System.get_env("PHX_SERVER") not in ~w(yes true 1),
    do: @moduletag(skip: "Run with just test-ui-browser and a free SERVER_PORT")

  @password "group-read-more-password"

  @hero "[data-id=group_hero]"

  @long_summary Enum.map_join(1..30, "\n\n", &"Line #{&1} of a long description.")

  setup %{conn: conn} do
    account = Bonfire.Me.Fake.fake_account!(%{credential: %{password: @password}})
    user = Bonfire.Me.Fake.fake_user!(account)

    %{conn: sign_in(conn, user), user: user}
  end

  test "a group with a long description shows Read more in its header, which shows the last line",
       %{conn: conn, user: user} do
    group =
      Bonfire.Classify.Simulate.fake_group!(user, %{
        name: "Long readers",
        summary: @long_summary,
        membership: "open",
        visibility: "global"
      })

    conn
    |> visit("/group/#{group.character.username}")
    |> assert_has(".phx-connected #{@hero}")
    |> assert_has("#{@hero} .read-more-btn", text: "Read more")
    |> assert_shown("Line 30 of", false, "control: the last line is clamped")
    |> click("#{@hero} .read-more-btn")
    |> assert_shown("Line 30 of", true, "the last line is shown after Read more")
  end

  test "a group with a short description shows no Read more", %{conn: conn, user: user} do
    group =
      Bonfire.Classify.Simulate.fake_group!(user, %{
        name: "Short readers",
        summary: "We read.",
        membership: "open",
        visibility: "global"
      })

    conn
    |> visit("/group/#{group.character.username}")
    |> assert_has(".phx-connected #{@hero}")
    |> assert_shown("We read.", true, "the description is shown")
    |> refute_has("#{@hero} .read-more-btn", text: "Read more")
  end

  defp sign_in(conn, user) do
    conn
    |> visit("/login")
    |> fill_in("Email address or @username", with: user.character.username)
    |> fill_in("Password (Min 10 characters)", with: @password)
    |> click("#login_submit_btn")
    |> assert_has(".phx-connected #sidebar-feeds-link")
  end

  # whether the paragraph holding `text` is laid out and not cut off by an element that clips its overflow (as a line clamp does), up to the hero (the page's own scroll container would clip a long text too), polled for up to 2 seconds as the hook settles after a click
  defp assert_shown(conn, text, expected, message) do
    evaluate(
      conn,
      """
      async ([selector, text, expected]) => {
        const shown = () => {
          const root = document.querySelector(selector);
          const line = root && [...root.querySelectorAll('p')].find(p => p.textContent.includes(text));
          if (!line) return 'not found';
          const rect = line.getBoundingClientRect();
          if (rect.height === 0) return false;
          for (let el = line.parentElement; el && el !== root.parentElement; el = el.parentElement) {
            if (getComputedStyle(el).overflowY !== 'visible' && rect.bottom > el.getBoundingClientRect().bottom + 1) return false;
          }
          return true;
        };
        for (let tries = 0; tries < 20 && shown() !== expected; tries++) await new Promise(done => setTimeout(done, 100));
        return shown();
      }
      """,
      [arg: [@hero, text, expected]],
      &assert(&1 == expected, "#{message}: expected shown? to be #{expected}, got #{inspect(&1)}")
    )
  end
end
