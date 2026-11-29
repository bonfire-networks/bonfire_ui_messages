defmodule Bonfire.UI.Messages.MessagesConversationPageTest do
  @moduledoc """
  A message opens in its discussion page (the `/messages/:id` route is retired), which reads as a private conversation: titled "Conversation", without boost and like counts, and with an empty state that fits a conversation.
  """
  use Bonfire.UI.Messages.ConnCase, async: false
  use Bonfire.Common.Utils

  alias Bonfire.Messages

  @moduletag :ui

  test "a message's page reads as a conversation, not a public thread" do
    a = fake_user!(fake_account!())
    b = fake_user!(fake_account!())

    {:ok, message} = Messages.send(a, %{post_content: %{html_body: "Hello there qx82"}}, b)

    conn(user: b, account: b.account)
    |> visit("/discussion/#{message.id}")
    |> wait_async()
    |> assert_has("main", text: "Hello there qx82")
    |> assert_has("[data-role=page_title]", text: "Conversation")
    |> refute_has("[data-role=fediverse_reactions]")
    |> assert_has("[data-id=thread_empty]", text: "Reply below to continue the conversation.")
    |> refute_has("[data-id=thread_empty]", text: "Be the first to share your thoughts.")
  end

  test "a message opened from the conversation list previews as a conversation too" do
    a = fake_user!(fake_account!())
    b = fake_user!(fake_account!())

    {:ok, message} = Messages.send(a, %{post_content: %{html_body: "Hello again qx83"}}, b)

    modal_assigns =
      Bonfire.UI.Social.ActivityLive.thread_preview_modal_assigns(
        message.id,
        message.id,
        nil,
        nil,
        message,
        nil
      )

    assert modal_assigns[:conversation] == true
    assert modal_assigns[:activity_type] == "Conversation"
  end
end
