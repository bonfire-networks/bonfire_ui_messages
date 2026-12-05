defmodule Bonfire.UI.Messages.MessagesListPreviewTest do
  @moduledoc """
  The conversation list shows the last message as one line of plain text: markdown is rendered and its markup taken out, as everywhere else a text is clamped to a line.
  """
  use Bonfire.UI.Messages.ConnCase, async: false
  use Bonfire.Common.Utils

  alias Bonfire.Messages

  @moduletag :ui

  test "the preview line shows a markdown message as plain text" do
    a = fake_user!(fake_account!())
    b = fake_user!(fake_account!())

    {:ok, _} =
      Messages.send(
        a,
        %{
          post_content: %{
            html_body: "Meet *tomorrow*, see [the list](https://example.local/list) qx81"
          }
        },
        b
      )

    conn(user: b, account: b.account)
    |> visit("/messages")
    |> wait_async()
    |> assert_has("p", text: "Meet tomorrow, see the list qx81")
    |> PhoenixTest.unwrap(fn view ->
      html = Phoenix.LiveViewTest.render(view)
      refute html =~ "*tomorrow*", "markdown emphasis shows as asterisks"
      refute html =~ "](https://example.local/list)", "a markdown link shows as its source"
      html
    end)
  end

  test "the inbox lists my threads, on load and when a new message arrives, without passing the LiveView socket as the other participant" do
    a = fake_user!(fake_account!())
    b = fake_user!(fake_account!())
    c = fake_user!(fake_account!())

    {:ok, _} =
      Messages.send(a, %{post_content: %{html_body: "inbox listing probe qx82"}}, b)

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        session =
          conn(user: b, account: b.account)
          |> visit("/messages")
          |> wait_async()
          |> assert_has("p", text: "inbox listing probe qx82")

        {:ok, _} =
          Messages.send(c, %{post_content: %{html_body: "live arrival probe qx83"}}, b)

        assert_has(session, "#message_threads", text: "live arrival probe qx83", timeout: 3000)
      end)

    refute log =~ "Expected an ID (ULID or UUID) or an object with one: phx-",
           "the socket id was read as the id of the user to list messages with"
  end
end
