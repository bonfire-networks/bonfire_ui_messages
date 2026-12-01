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
end
